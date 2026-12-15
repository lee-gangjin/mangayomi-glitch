part of '../../../../modules/novel/tts/novel_tts_service.dart';

(int, int)? Function(int? paused)? novelTtsStartGlitch;
bool Function()? novelTtsCompletedGlitch;
bool Function()? novelTtsCancelGlitch;
bool novelTtsElsewhereGlitch = false;

bool novelTtsDetachedGlitch() =>
    novelTtsElsewhereGlitch ||
    NovelTtsService.instance.state == TtsState.stopped;

void novelTtsStateGlitch(TtsState state) {
  if (state != TtsState.playing) novelTtsCancelGlitch?.call();
}

extension NovelPageTtsGlitch on NovelTtsService {
  void interruptContinuationGlitch() {
    if (novelTtsCancelGlitch?.call() == true) _setState(TtsState.stopped);
  }

  Future<void> speakVisibleGlitch(String html) {
    final at = novelTtsStartGlitch?.call(null);
    return speak(html, startIndex: at?.$1 ?? 0, startOffset: at?.$2 ?? 0);
  }

  Future<void> resumeVisibleGlitch() async {
    final at = _state == TtsState.paused
        ? novelTtsStartGlitch?.call(_currentIndex)
        : null;
    if (at != null) {
      await jumpTo(at.$1);
      _resumeOffset = at.$2;
    }
    await resume();
  }

  String highlightPageGlitch(String html, int paragraph, int start, int end) {
    if (paragraph < 0) return html;
    final doc = html_parser.parse(html);
    for (final block in doc.querySelectorAll('[data-tts-index="$paragraph"]')) {
      block.attributes['data-tts-active'] = 'true';
      if (start >= 0 && end > start) {
        final offset =
            int.tryParse(block.attributes['data-tts-offset'] ?? '') ?? 0;
        final leading =
            int.tryParse(block.attributes['data-tts-leading'] ?? '') ?? 0;
        final localLeading = block.text.length - block.text.trimLeft().length;
        final adjustment = leading - offset - localLeading;
        _highlightWordInElement(block, start + adjustment, end + adjustment);
      }
    }
    return doc.outerHtml;
  }

  void keepBackgroundSessionGlitch() {
    final tts = _flutterTts;
    if (tts is FlutterTtsGlitch && _state != TtsState.stopped) {
      unawaited(tts.backgroundSessionGlitch(force: true));
    }
  }

  Future<void> engineChangedGlitch() async {
    novelTtsCancelGlitch?.call();
    final tts = _flutterTts;
    if (tts is! FlutterTtsGlitch) return;
    await _stopCurrentUtterance();
    _setState(TtsState.stopped);
    await tts.useEngineGlitch();
  }
}
