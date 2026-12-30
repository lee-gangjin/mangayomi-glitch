import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:media_kit/media_kit.dart';
import 'package:mangayomi/glitch/modules/anime/utils/subtitle_tracks_glitch.dart';
import 'package:mangayomi/glitch/repositories/subtitle_translation_cache_glitch.dart';
import 'package:mangayomi/utils/extension_request.dart';
import 'package:mangayomi/glitch/services/translate/ai_api_glitch.dart';
import 'package:mangayomi/glitch/services/translate/subtitle_document_glitch.dart';
import 'package:mangayomi/glitch/services/translate/subtitle_diagnostic_glitch.dart';
import 'package:mangayomi/glitch/services/translate/subtitle_translation_glitch.dart';
import 'package:mangayomi/repositories/db_write_queue.dart';
import 'package:path_provider/path_provider.dart';

final _players = Expando<SubtitleTranslationPlayerGlitch>();
SubtitleTranslationPlayerGlitch subtitleTranslationPlayerGlitch(
  Player player,
) => _players[player] ??= SubtitleTranslationPlayerGlitch(player);

class SubtitleTranslationPlayerGlitch extends ChangeNotifier {
  SubtitleTranslationPlayerGlitch(this.player);
  final Player player;
  String provider = 'openai', source = 'auto', target = 'ko';
  SubtitleTranslationModeGlitch mode = SubtitleTranslationModeGlitch.off;
  Object? error;
  bool loading = false;
  SubtitleTrack? _original;
  SubtitleTranslationGlitch? _translation;
  GlitchRequestCancellation? _load;
  StreamSubscription<Duration>? _position;
  Directory? _temporary;
  final _writes = DbWriteQueue();
  final _generated = <String>{};
  int _generation = 0, _revision = 0;
  String? _rendered;
  String? _decodedLines;
  String? _instructions;
  final _subtitleOptions = <String, String>{};
  bool _embedded = false;
  bool _translatedActive = false;
  Set<String> _displayedTranslations = {};
  Object? _renderFailure;
  double _delay = 0, _speed = 1;
  bool _closed = false, _clockReading = false;
  Object? _reportedFailure;

  void _failed(Object failure, String stage) {
    error = failure;
    if (identical(failure, _reportedFailure)) return;
    _reportedFailure = failure;
    recordSubtitleFailureGlitch(stage, failure);
  }

  NativePlayer get _native => player.platform as NativePlayer;

  void refresh() {
    if (!_closed) notifyListeners();
  }

  Future<void> refreshClock() => _tick();

  List<String> displayLines(List<String> lines) =>
      _embedded &&
          mode == SubtitleTranslationModeGlitch.translated &&
          _translatedActive &&
          lines.length > 1 &&
          lines[1].isNotEmpty
      ? [lines[1]]
      : lines;

  Future<void> setMode(
    SubtitleTranslationModeGlitch value, {
    Map<String, String> headers = const {},
    String mediaIdentity = '',
  }) async {
    if (_closed) return;
    if (value == SubtitleTranslationModeGlitch.off) {
      await stop();
      return;
    }
    if (_translation != null &&
        _instructions == aiApiSettingGlitch.current.subtitleInstructions) {
      mode = value;
      if (!_embedded) _rendered = null;
      _changed();
      return;
    }
    final stopping = stop();
    final generation = _generation;
    await stopping;
    if (_closed || generation != _generation) return;
    mode = value;
    error = null;
    loading = true;
    notifyListeners();
    final cancellation = _load = GlitchRequestCancellation();
    var stage = 'track';
    try {
      if (player.platform is! NativePlayer) {
        throw const FormatException('subtitle_text_unavailable');
      }
      final sid = (await _native.getProperty('sid')).trim();
      final original = subtitleTracksGlitch(player).canonical(
        SubtitleTrack(
          sid,
          player.state.track.subtitle.title,
          player.state.track.subtitle.language,
        ),
      );
      stage = 'read';
      final content = await _read(original, headers, cancellation);
      cancellation.throwIfCancelled();
      stage = 'parse';
      final document = content == null
          ? SubtitleDocumentGlitch.decoded(const [])
          : SubtitleDocumentGlitch.parse(content);
      stage = 'settings';
      await aiApiSettingGlitch.load();
      final setting = aiApiSettingGlitch.current;
      _instructions = setting.subtitleInstructions;
      final chosenProvider = provider;
      stage = 'credentials';
      final key = await AiApiKeysGlitch.read(chosenProvider);
      cancellation.throwIfCancelled();
      if (generation != _generation || _closed) return;
      final chosenSource = source, chosenTarget = target;
      stage = 'track';
      final identity = jsonEncode([
        mediaIdentity,
        original.title,
        original.language,
        if (content == null) original.id,
        if (content == null) await _native.getProperty('path'),
      ]);
      cancellation.throwIfCancelled();
      stage = 'cache';
      final translation = SubtitleTranslationGlitch(
        document: document,
        cacheKey: subtitleCacheKeyGlitch(
          identity,
          content ?? 'decoded-subtitles-v1',
          chosenProvider,
          setting,
          chosenSource,
          chosenTarget,
          key,
        ),
        cache: subtitleTranslationCacheGlitch,
        decoded: content == null,
        translate: (texts, token) => aiApiTranslateGlitch(
          chosenProvider,
          texts,
          key: key,
          model: setting.model(chosenProvider),
          base: setting.endpoint(chosenProvider),
          source: chosenSource,
          target: chosenTarget,
          instructions: setting.subtitleInstructions,
          outputTokens: setting.outputTokens,
          subtitle: true,
          cancellation: token,
          retryRateLimit: false,
        ),
      );
      _original = original;
      _embedded = content == null;
      _translation = translation;
      await translation.load();
      cancellation.throwIfCancelled();
      if (generation != _generation || _closed) {
        return;
      }
      if (_embedded) {
        stage = 'display';
        for (final option in [
          'sub-visibility',
          'secondary-sid',
          'secondary-sub-visibility',
          'secondary-sub-delay',
        ]) {
          final value = await _native.getProperty(option);
          cancellation.throwIfCancelled();
          _subtitleOptions[option] = value;
        }
      }
      translation.addListener(_changed);
      _position = player.stream.position.listen((_) => unawaited(_tick()));
      await _tick();
      _changed();
    } on GlitchRequestCancelled {
      return;
    } catch (failure) {
      if (generation != _generation || _closed) return;
      await stop();
      _failed(failure, stage);
      notifyListeners();
    } finally {
      if (generation == _generation && !_closed) {
        loading = false;
        notifyListeners();
      }
    }
  }

  Future<String?> _read(
    SubtitleTrack track,
    Map<String, String> headers,
    GlitchRequestCancellation cancellation,
  ) async {
    if (track.data) return track.id;
    final tracks = subtitleTracksGlitch(player);
    final managed = await tracks.readRemote(track, cancellation: cancellation);
    cancellation.throwIfCancelled();
    if (managed != null) return managed;
    headers = tracks.headersFor(track, headers);
    if (track.id == 'no' || track.id == 'auto') {
      throw const FormatException('subtitle_track_unselected');
    }
    var location = track.uri ? track.id : '';
    if (location.isEmpty) {
      final tracks = jsonDecode(await _native.getProperty('track-list'));
      if (tracks is List) {
        for (final candidate in tracks) {
          if (candidate is! Map ||
              candidate['type'] != 'sub' ||
              '${candidate['id']}' != track.id) {
            continue;
          }
          if (candidate['external-filename'] is String) {
            location = candidate['external-filename'] as String;
          } else if (candidate['external'] != true &&
              const {
                'ass',
                'ssa',
                'subrip',
                'srt',
                'webvtt',
                'mov_text',
                'text',
              }.contains(candidate['codec'])) {
            return null;
          } else {
            throw const FormatException('subtitle_text_unavailable');
          }
          break;
        }
      }
    }
    if (location.isEmpty) {
      throw const FormatException('subtitle_text_unavailable');
    }
    final uri = Uri.tryParse(location);
    if (uri?.scheme == 'http' || uri?.scheme == 'https') {
      return openSubtitleAddressGlitch(uri!, headers, cancellation, (
        status,
        body,
      ) async {
        if (status != 200) throw FormatException('subtitle_load', status);
        final bytes = <int>[];
        await for (final chunk in body) {
          if (bytes.length + chunk.length > 4 * 1024 * 1024) {
            throw const FormatException('subtitle_too_large');
          }
          bytes.addAll(chunk);
        }
        return utf8.decode(bytes);
      });
    }
    final file = uri?.scheme == 'file' ? File.fromUri(uri!) : File(location);
    if (await file.length() > 4 * 1024 * 1024) {
      throw const FormatException('subtitle_too_large');
    }
    return file.readAsString();
  }

  Future<void> _tick() async {
    if (_closed || _translation == null || _clockReading) return;
    _clockReading = true;
    final generation = _generation;
    var stage = 'clock';
    try {
      _delay = double.tryParse(await _native.getProperty('sub-delay')) ?? 0;
      _speed = double.tryParse(await _native.getProperty('sub-speed')) ?? 1;
      if (_embedded) {
        stage = 'read';
        final lines = await _native.getProperty('sub-lines');
        if (!_closed && generation == _generation && lines != _decodedLines) {
          stage = 'parse';
          final rows = jsonDecode(lines);
          if (rows is! List) {
            throw const FormatException('subtitle_text_unavailable');
          }
          _translation!.document = SubtitleDocumentGlitch.decoded(rows);
          _decodedLines = lines;
        }
      }
      if (!_closed && generation == _generation) {
        stage = 'translate';
        _translation?.update(
          subtitlePositionGlitch(player.state.position, _delay, _speed),
        );
        if (_embedded) _changed();
      }
    } catch (failure) {
      if (!_closed && generation == _generation) {
        _failed(failure, stage);
        notifyListeners();
      }
    } finally {
      _clockReading = false;
    }
  }

  void _changed() {
    if (_closed) return;
    error = _translation?.error ?? _renderFailure;
    if (error != null) {
      _failed(error!, _translation?.error != null ? 'translate' : 'display');
    }
    final translation = _translation;
    final generation = _generation;
    if (_embedded && translation != null) {
      final active = translation.document.window(
        subtitlePositionGlitch(player.state.position, _delay, _speed),
        ahead: 0,
      );
      _translatedActive =
          _generated.isNotEmpty &&
          active.isNotEmpty &&
          active.every((cue) => _displayedTranslations.contains(cue.id));
      final visibility =
          mode == SubtitleTranslationModeGlitch.translated && _translatedActive
          ? 'no'
          : _subtitleOptions['sub-visibility'] ?? 'yes';
      unawaited(
        _writes
            .run(() async {
              if (_closed || generation != _generation) return;
              await _native.setProperty('sub-visibility', visibility);
              await _native.setProperty('secondary-sub-delay', '$_delay');
            })
            .catchError((Object failure) {
              if (!_closed && generation == _generation) {
                _failed(failure, 'display');
                notifyListeners();
              }
            }),
      );
    }
    notifyListeners();
    if (translation == null ||
        translation.translations.isEmpty ||
        _renderFailure != null) {
      return;
    }
    final text = _embedded
        ? translation.document.renderDecoded(translation.translations)
        : translation.document.render(translation.translations, mode);
    if (text.isEmpty) return;
    if (text == _rendered) return;
    _rendered = text;
    final displayed = {
      for (final cue in translation.document.cues)
        if (translation.translations.containsKey(cue.id)) cue.id,
    };
    unawaited(
      _writes
          .run(() async {
            if (_closed || generation != _generation) return;
            final directory = _temporary ??= await Directory(
              (await getTemporaryDirectory()).path,
            ).createTemp('glitch-subtitles-');
            final file = File(
              '${directory.path}/${++_revision}.${translation.document.extension}',
            );
            await file.writeAsString(text);
            if (_closed || generation != _generation) return;
            await _native.command([
              'sub-add',
              file.path,
              _embedded ? 'auto' : 'select',
              'AI',
              target,
            ]);
            String id;
            if (_embedded) {
              final tracks =
                  jsonDecode(await _native.getProperty('track-list')) as List;
              final loaded = tracks.lastWhere(
                (track) =>
                    track['type'] == 'sub' &&
                    track['external-filename'] == file.path,
              );
              id = '${loaded['id']}';
            } else {
              id = (await _native.getProperty('sid')).trim();
            }
            if ((int.tryParse(id) ?? 0) <= 0) {
              throw const FormatException('subtitle_load');
            }
            _generated.add(id);
            subtitleTracksGlitch(player).alias(id, _original!);
            if (_embedded) {
              if (_closed || generation != _generation) return;
              _displayedTranslations = displayed;
              _changed();
              await _native.setProperty('secondary-sid', id);
              await _native.setProperty(
                'secondary-sub-visibility',
                _subtitleOptions['sub-visibility'] ?? 'yes',
              );
            }
            for (final old in _generated.where((v) => v != id).toList()) {
              await _native.command(['sub-remove', old]);
              _generated.remove(old);
              subtitleTracksGlitch(player).removeAlias(old);
            }
            await for (final old in directory.list()) {
              if (old is File && old.path != file.path) await old.delete();
            }
          })
          .catchError((Object failure) {
            if (!_closed && generation == _generation) {
              _failed(failure, 'display');
              _renderFailure = failure;
              _displayedTranslations.clear();
              _rendered = null;
              _changed();
            }
          }),
    );
  }

  void retry() {
    _reportedFailure = null;
    _renderFailure = null;
    _rendered = null;
    _translation?.retry();
    _changed();
  }

  Future<void> stop({bool restore = true}) async {
    ++_generation;
    _load?.cancel();
    _load = null;
    final positionCancellation = _position?.cancel();
    _position = null;
    _translation?.removeListener(_changed);
    _translation?.dispose();
    _translation = null;
    mode = SubtitleTranslationModeGlitch.off;
    error = null;
    _reportedFailure = null;
    _renderFailure = null;
    loading = false;
    _rendered = null;
    await positionCancellation;
    await _writes.run(() async {
      try {
        for (final entry in _subtitleOptions.entries) {
          await _native.setProperty(entry.key, entry.value);
        }
        if (restore && _original != null) {
          await setSubtitleTrackGlitch(player, _original!);
        }
        for (final id in _generated) {
          await _native.command(['sub-remove', id]);
          subtitleTracksGlitch(player).removeAlias(id);
        }
      } catch (failure) {
        _failed(failure, 'restore');
      } finally {
        _generated.clear();
        _subtitleOptions.clear();
        _embedded = false;
        _translatedActive = false;
        _displayedTranslations.clear();
        _decodedLines = null;
        _original = null;
        final directory = _temporary;
        _temporary = null;
        if (directory != null && await directory.exists()) {
          await directory.delete(recursive: true);
        }
      }
    });
    if (!_closed) notifyListeners();
  }

  Future<void> close() async {
    _closed = true;
    await stop(restore: false);
    super.dispose();
  }
}
