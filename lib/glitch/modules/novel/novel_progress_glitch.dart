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
      _saveNovelProgressGlitch(popping: true);
    },
    child: child,
  );

  void _saveNovelProgressGlitch({
    bool popping = false,
    bool disposing = false,
  }) {
    if (scrolled) readerController.setChapterOffset(offset, maxOffset, true);
    final seconds = readingStopwatch.elapsed.inSeconds;
    readingStopwatch.reset();
    final controller = readerController;
    if (disposing && identical(_popHistoryGlitch, controller) && seconds == 0) {
      return;
    }
    final write = controller.setHistoryUpdate(elapsedSeconds: seconds);
    if (popping) {
      _popHistoryGlitch = controller;
      unawaited(
        write.catchError(
          (Object error) =>
              controller.setHistoryUpdate(elapsedSeconds: seconds),
        ),
      );
    } else {
      unawaited(write);
    }
  }
}
