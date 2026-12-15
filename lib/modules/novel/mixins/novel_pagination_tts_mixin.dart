import 'package:mangayomi/modules/reader_common/engine/reader_page_controller.dart';
import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/modules/novel/novel_reader_controller_provider.dart';
import 'package:mangayomi/modules/novel/tts/novel_tts_service.dart';
import 'package:mangayomi/modules/novel/utils/novel_paginator.dart';
import 'package:mangayomi/src/rust/api/epub.dart';

/// Encapsulates discrete-page/double-page spread pagination caching,
/// mode-transition progress preservation, and Text-to-Speech (TTS)
/// synchronization for the Novel Reader.
mixin NovelPaginationAndTtsMixin<T extends ConsumerStatefulWidget>
    on ConsumerState<T> {
  // ── Host State Contract ───────────────────────────────────────────────────
  Chapter get chapter;
  EpubNovel? get epubBook;
  NovelReaderController get readerController;
  ScrollController get scrollController;
  StreamController<double> get rebuildDetail;
  double get offset;
  set offset(double value);
  double get maxOffset;
  set maxOffset(double value);
  bool get scrolled;
  set scrolled(bool value);

  // ── Pagination State ──────────────────────────────────────────────────────
  ReaderMode? lastReaderMode;
  final spreadController = ReaderPageController();
  int currentSpreadIndex = 0;
  NovelPaginationResult? cachedPagination;

  // ── TTS State ─────────────────────────────────────────────────────────────
  bool get ttsSupported => !Platform.isLinux;
  bool showTts = false;
  String? currentHtmlContent;

  /// How long the current chapter takes to read, worked out once when its
  /// text arrives, for the time left beside the progress slider.
  double? chapterMinutes;
  final ValueNotifier<({int paragraph, int wordStart, int wordEnd})>
  ttsProgress = ValueNotifier((paragraph: -1, wordStart: -1, wordEnd: -1));
  StreamSubscription<int>? _ttsIndexSub;
  StreamSubscription<TtsState>? _ttsStateSub;
  StreamSubscription<TtsWordProgress>? _ttsWordSub;

  void initTtsSubscriptions() {
    _ttsIndexSub = NovelTtsService.instance.paragraphIndexStream.listen((i) {
      if (novelTtsDetachedGlitch()) return; // GLITCH
      ttsProgress.value = (paragraph: i, wordStart: -1, wordEnd: -1);
      scrollToTtsParagraph(i);
    });
    _ttsStateSub = NovelTtsService.instance.stateStream.listen((s) {
      if (s == TtsState.stopped) {
        ttsProgress.value = (paragraph: -1, wordStart: -1, wordEnd: -1);
      }
    });
    _ttsWordSub = NovelTtsService.instance.wordProgressStream.listen((wp) {
      ttsProgress.value = (
        paragraph: wp.paragraphIndex,
        wordStart: wp.startOffset,
        wordEnd: wp.endOffset,
      );
    });
  }

  void disposePaginationAndTts() {
    spreadController.dispose();
    _ttsIndexSub?.cancel();
    _ttsStateSub?.cancel();
    _ttsWordSub?.cancel();
    ttsProgress.dispose();
    NovelTtsService.instance.stop();
  }

  void scrollToTtsParagraph(int index);
}
