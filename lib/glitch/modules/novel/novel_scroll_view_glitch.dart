part of '../../../modules/novel/novel_reader_view.dart';

class _NovelTtsIndexGlitch {
  String? _source;
  (String, int)? _indexed;
  (String, int) read(String html) {
    if (_source != html) {
      _source = html;
      _indexed = NovelTtsService.instance.highlightHtml(html, -1);
    }
    return _indexed!;
  }
}

extension _NovelScrollViewGlitch on _NovelWebViewState {
  void _novelReaderTapGlitch([double? offset]) => _novelScrollTapGlitch.run(
    () => offset == null ? _isViewFunction() : _onBtnTapped(offset),
    continuous: _readerMode.isContinuous,
  );
}

extension _NovelBoundaryGlitch on _NovelWebViewState {
  Future<bool> _novelGoToChapterGlitch(
    bool next, {
    bool fromTts = false,
  }) async {
    if (!fromTts) _sequenceGlitch.cancelTts(stop: true);
    if (_sequenceGlitch.restoring && !fromTts) return false;
    if (next
        ? !readerController.hasNextChapter
        : !readerController.hasPreviousChapter) {
      return false;
    }
    final target = next
        ? readerController.getNextChapter()
        : readerController.getPrevChapter();
    if (next &&
        !await confirmSkippingMissingChapters(
          context,
          readerController,
          target,
        )) {
      return false;
    }
    if (!mounted || (fromTts && !_sequenceGlitch.ttsContinuation.pending)) {
      return false;
    }
    await _sequenceGlitch.go(target, progress: next ? 0 : 1, fromTts: fromTts);
    return true;
  }
}
