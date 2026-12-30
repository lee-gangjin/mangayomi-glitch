import 'package:media_kit/media_kit.dart';

import 'dart:async';

import 'package:mangayomi/models/video.dart' as vid;
import 'package:mangayomi/glitch/services/http/media_request_glitch.dart';
import 'package:mangayomi/utils/extension_request.dart';
import 'package:mangayomi/glitch/services/wireguard/exit_route_glitch.dart';
import 'package:mangayomi/glitch/services/http/subtitle_request_glitch.dart';

export 'package:mangayomi/glitch/services/http/subtitle_request_glitch.dart'
    show openSubtitleAddressGlitch;

bool mediaTracksReadyGlitch(PlayerState state) =>
    state.tracks.video.any((track) => track.id != 'auto' && track.id != 'no') ||
    state.tracks.audio.any((track) => track.id != 'auto' && track.id != 'no');

final _subtitleTracks = Expando<SubtitleTracksGlitch>();
SubtitleTracksGlitch subtitleTracksGlitch(Player player) =>
    _subtitleTracks[player] ??= SubtitleTracksGlitch();

class SubtitleTracksGlitch {
  final _sources = <String, SubtitleTrack>{};
  final _headers = <String, Map<String, String>>{};
  final _legacyHeaders = <String, Map<String, String>>{};
  final _content = <String, String>{};
  final _requests = <MediaRequestGlitch>{};
  Future<void> _queue = Future.value();
  int _generation = 0;

  void reset() {
    _generation++;
    _sources.clear();
    _headers.clear();
    _legacyHeaders.clear();
    _content.clear();
    for (final request in _requests.toList()) {
      request.close();
    }
    _requests.clear();
  }

  void configure(List<vid.Video> videos, String selectedUrl) {
    final ordered = [
      ...videos.where((v) => v.url == selectedUrl),
      ...videos.where((v) => v.url != selectedUrl),
    ];
    for (final video in ordered) {
      for (final track in video.subtitles ?? const <vid.Track>[]) {
        final file = track.file;
        if (file == null || _legacyHeaders.containsKey(file)) continue;
        _legacyHeaders[file] = Map.of(video.headers ?? {});
        if (track.headers != null) {
          _headers[file] = ExitRouteGlitch.stamp(
            Map.of(track.headers!),
            ExitRouteGlitch.of(video.headers),
          );
        }
      }
    }
  }

  Map<String, String> headersFor(
    SubtitleTrack track,
    Map<String, String> fallback,
  ) =>
      _headers[canonical(track).id] ??
      _legacyHeaders[canonical(track).id] ??
      fallback;

  Future<String?> readRemote(
    SubtitleTrack track, {
    MediaRequestGlitch? client,
    GlitchRequestCancellation? cancellation,
  }) async {
    final source = canonical(track);
    final headers = _headers[source.id];
    if (!source.uri || headers == null) return null;
    if (_content[source.id] case final text?) return text;
    final generation = _generation;
    final request = client ?? MediaRequestGlitch();
    _requests.add(request);
    try {
      final text = await readSubtitleGlitch(
        source.id,
        headers,
        cancellation ?? GlitchRequestCancellation(),
        client: request,
      );
      if (_generation != generation) throw const FormatException('closed');
      if (_content.length >= 4) _content.remove(_content.keys.first);
      _content[source.id] = text;
      return text;
    } catch (error) {
      throw FormatException(
        'Subtitle request failed: ${error is FormatException && error.source == null ? error.message : 'connection'}',
      );
    } finally {
      _requests.remove(request);
    }
  }

  SubtitleTrack canonical(SubtitleTrack track) =>
      track.uri || track.data ? track : _sources[track.id] ?? track;

  void alias(String id, SubtitleTrack source) =>
      _sources[id] = canonical(source);

  void removeAlias(String id) => _sources.remove(id);

  bool selected(SubtitleTrack? candidate, SubtitleTrack? effective) =>
      candidate != null &&
      effective != null &&
      candidate.id != 'no' &&
      candidate.id != 'auto' &&
      canonical(candidate) == canonical(effective);

  Future<void> select(
    SubtitleTrack requested, {
    required Future<void> Function(SubtitleTrack) apply,
    required Future<String> Function(SubtitleTrack) load,
  }) {
    final generation = _generation;
    final source = canonical(requested);
    final operation = _queue.then((_) async {
      if (generation != _generation) return;
      if (!source.uri && !source.data) return apply(source);
      String? id;
      for (final entry in _sources.entries) {
        if (entry.value == source) {
          id = entry.key;
          break;
        }
      }
      id ??= await load(source);
      if (generation != _generation) return;
      if ((int.tryParse(id) ?? 0) <= 0) {
        throw StateError('External subtitle was not loaded');
      }
      _sources[id] = source;
      await apply(SubtitleTrack(id, source.title, source.language));
    });
    _queue = operation.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return operation;
  }
}

Future<void> setSubtitleTrackGlitch(Player player, SubtitleTrack track) {
  final native = player.platform;
  if (native is! NativePlayer) return player.setSubtitleTrack(track);
  return subtitleTracksGlitch(player).select(
    track,
    apply: (resolved) async {
      if ((await native.getProperty('sid')).trim() != resolved.id ||
          player.state.track.subtitle != resolved) {
        await player.setSubtitleTrack(resolved);
      }
    },
    load: (source) async {
      final text = await subtitleTracksGlitch(player).readRemote(source);
      if (text != null) {
        await player.setSubtitleTrack(
          SubtitleTrack.data(
            text,
            title: source.title,
            language: source.language,
          ),
        );
      } else if (source.uri) {
        await native.command([
          'sub-add',
          source.id,
          'cached',
          source.title ?? 'external',
          source.language ?? 'auto',
        ]);
      } else {
        await player.setSubtitleTrack(source);
      }
      return (await native.getProperty('sid')).trim();
    },
  );
}
