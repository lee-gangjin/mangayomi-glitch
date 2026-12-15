part of '../../../modules/novel/novel_reader_view.dart';

mixin _NovelTtsAwayGlitch {
  _NovelWebViewState get reader;
  int get active;
  bool get disposed;
  Future<void> go(Chapter target, {double progress, bool fromTts});

  StreamSubscription<TtsState>? ttsStates;
  void ttsListen() =>
      ttsStates = NovelTtsService.instance.stateStream.listen(ttsState);

  void ttsDispose() {
    ttsBackground.cancel();
    unawaited(ttsStates?.cancel());
    ttsReturned();
    NovelTtsSessionGlitch.stop();
  }

  ProviderSubscription<void>? ttsSubscription;
  NovelReaderController? ttsAwayController;
  bool ttsFinishedHere = false;
  late final ttsBackground = NovelTtsBackgroundGlitch(
    next: (_) => novelTtsNextGlitch(ttsController),
    html: (chapter) => novelTtsHtmlGlitch(
      ProviderScope.containerOf(reader.context, listen: false),
      chapter,
    ),
    finished: (_) {
      ttsFinishedHere |= ttsAwayController == null;
      ttsController.setChapterOffset(1, 1, true);
    },
    started: (chapter) {
      novelTtsElsewhereGlitch = true;
      ttsSubscription?.close();
      final provider = novelReaderControllerProvider(chapter: chapter);
      ttsSubscription = reader.ref.listenManual(provider, (_, _) {});
      final controller = reader.ref.read(provider.notifier);
      ttsAwayController = controller;
      unawaited(controller.setHistoryUpdate());
    },
  );

  NovelReaderController get ttsController =>
      ttsAwayController ?? reader.readerController;

  bool get ttsAway =>
      NovelDefaultsGlitch.current.ttsBackground &&
      (ttsBackground.chapter != null || !WidgetsBinding.instance.framesEnabled);

  void ttsState(TtsState state) {
    if (state == TtsState.stopped) {
      NovelTtsSessionGlitch.stop();
    } else if (NovelDefaultsGlitch.current.ttsBackground) {
      final controller = ttsController;
      NovelTtsSessionGlitch.start(
        controller.chapter.name ?? '',
        controller.getMangaName(),
      );
    }
  }

  void ttsForeground() {
    final target = ttsBackground.chapter;
    if (disposed || target == null) return;
    if (target.id == active) {
      ttsReturned();
    } else {
      go(target, fromTts: true);
    }
  }

  void ttsReturned() {
    if (ttsFinishedHere) reader.readerController.setChapterOffset(1, 1, true);
    ttsFinishedHere = false;
    ttsBackground.chapter = null;
    ttsAwayController = null;
    ttsSubscription?.close();
    ttsSubscription = null;
    novelTtsElsewhereGlitch = false;
  }
}
