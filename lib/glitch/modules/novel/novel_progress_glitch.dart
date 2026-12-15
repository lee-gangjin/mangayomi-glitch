part of '../../../modules/novel/novel_reader_view.dart';

extension _NovelProgressViewGlitch on _NovelWebViewState {
  Widget _novelProgressBannerGlitch(PageMode mode, [ReaderItem? item]) =>
      Visibility.maintain(
        visible: item == null || item.kind == ReaderItemKind.page,
        child: NovelScrollProgressBanner(
          rebuildStream: rebuildDetail.stream,
          isContinuous: _readerMode.isContinuous,
          cachedPagination: () => item == null
              ? cachedPagination
              : _sequenceGlitch.entries[item.chapter]?.pages,
          effectivePageMode: mode,
          currentSpreadIndex: () => item?.part ?? currentSpreadIndex,
          offset: () => offset,
          maxOffset: () => maxOffset,
        ),
      );

  Widget _withNovelProgressGlitch(Widget child) => PopScope<void>(
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) return;
      readingStopwatch.stop();
      _saveNovelProgressGlitch();
    },
    child: child,
  );

  void _saveNovelProgressGlitch() {
    if (scrolled) readerController.setChapterOffset(offset, maxOffset, true);
    final seconds = readingStopwatch.elapsed.inSeconds;
    readingStopwatch.reset();
    unawaited(readerController.setHistoryUpdate(elapsedSeconds: seconds));
  }
}
