import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:mangayomi/glitch/repositories/subtitle_translation_cache_glitch.dart';
import 'package:mangayomi/glitch/services/isolate_service_glitch.dart';
import 'package:mangayomi/glitch/services/translate/ai_api_glitch.dart';
import 'package:mangayomi/glitch/services/translate/subtitle_document_glitch.dart';

typedef SubtitleTranslateGlitch = Future<List<String>> Function(
  List<String>,
  GlitchRequestCancellation,
);

class SubtitleTranslationGlitch extends ChangeNotifier {
  SubtitleTranslationGlitch({
    required this.document,
    required this.translate,
    required this.cacheKey,
    required this.cache,
    this.decoded = false,
  });
  SubtitleDocumentGlitch document;
  final bool decoded;
  final SubtitleTranslateGlitch translate;
  final SubtitleTranslationCacheGlitch cache;
  final String cacheKey;
  final translations = <String, String>{};
  final _failed = <String>{};
  List<SubtitleCueGlitch> _window = [];
  Set<String> _runningIds = {};
  GlitchRequestCancellation? _request;
  bool _closed = false, _busy = false;
  Object? error;

  Future<void> load() async {
    final saved = await cache.read(cacheKey);
    if (_closed) return;
    final ids = document.cues.map((cue) => cue.id).toSet();
    translations.addAll(
      Map.fromEntries(
        saved.entries.where((entry) => decoded || ids.contains(entry.key)),
      ),
    );
    notifyListeners();
  }

  void update(Duration position) {
    if (_closed) return;
    _window = document.window(position);
    final ids = _window.map((cue) => cue.id).toSet();
    _failed.removeWhere((id) => !ids.contains(id));
    if (_runningIds.isNotEmpty && !_runningIds.any(ids.contains)) {
      _request?.cancel();
    }
    if (!_busy) unawaited(_pump());
  }

  Future<void> _pump() async {
    if (_closed || _busy) return;
    final selected = <SubtitleCueGlitch>[];
    final texts = <String>[];
    for (final cue in _window) {
      if (translations.containsKey(cue.id) || _failed.contains(cue.id)) {
        continue;
      }
      final segments = cue.segments;
      if (segments.isEmpty) {
        translations[cue.id] = cue.text;
        continue;
      }
      if (segments.length > 64 || segments.join().length > 8000) {
        _failed.add(cue.id);
        continue;
      }
      if (texts.length + segments.length > 64 ||
          texts.join().length + segments.join().length > 8000) {
        break;
      }
      selected.add(cue);
      texts.addAll(segments);
    }
    if (selected.isEmpty) return;
    _busy = true;
    final cancellation = _request = GlitchRequestCancellation();
    _runningIds = selected.map((cue) => cue.id).toSet();
    try {
      final translated = await translate(texts, cancellation);
      cancellation.throwIfCancelled();
      if (_closed) return;
      if (translated.length != texts.length) {
        throw const FormatException('subtitle_segments');
      }
      var offset = 0;
      final additions = <String, String>{};
      for (final cue in selected) {
        final count = cue.segments.length;
        additions[cue.id] = cue.translated(
          translated.sublist(offset, offset + count),
        );
        offset += count;
      }
      translations.addAll(additions);
      while (translations.length > 512) {
        translations.remove(translations.keys.first);
      }
      error = null;
      notifyListeners();
      try {
        await cache.write(cacheKey, additions);
      } catch (_) {}
    } on GlitchRequestCancelled {
      return;
    } catch (failure) {
      if (_closed) return;
      error = failure;
      _failed.addAll(selected.map((cue) => cue.id));
      notifyListeners();
    } finally {
      _request = null;
      _runningIds = {};
      _busy = false;
      if (!_closed) unawaited(_pump());
    }
  }

  void retry() {
    _failed.clear();
    error = null;
    if (!_busy) unawaited(_pump());
  }

  @override
  void dispose() {
    _closed = true;
    _request?.cancel();
    super.dispose();
  }
}

String subtitleCacheKeyGlitch(
  String identity,
  String content,
  String provider,
  AiApiSettingGlitch setting,
  String source,
  String target,
  String credential,
) => sha256
    .convert(
      utf8.encode(
        jsonEncode([
          'subtitle-v1',
          identity,
          content,
          provider,
          setting.model(provider),
          setting.endpoint(provider)?.toString(),
          setting.mangaInstructions,
          setting.outputTokens,
          source,
          target,
          sha256.convert(utf8.encode(credential)).toString(),
        ]),
      ),
    )
    .toString();

Duration subtitlePositionGlitch(
  Duration playback,
  double delay,
  double speed,
) => Duration(
  microseconds:
      ((playback.inMicroseconds - delay * Duration.microsecondsPerSecond) /
              (speed.isFinite && speed > 0 ? speed : 1))
          .round(),
);
