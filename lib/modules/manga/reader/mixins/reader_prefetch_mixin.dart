import 'package:mangayomi/glitch/modules/manga/reader/translate_prefetch_glitch.dart'
    show translatePrefetchAmountProviderGlitch; // GLITCH
import 'package:mangayomi/glitch/modules/manga/reader/translate_status_glitch.dart'; // GLITCH
import 'package:mangayomi/providers/l10n_providers.dart'; // GLITCH
import 'package:mangayomi/glitch/services/translate/page_translate_glitch.dart'; // GLITCH
import 'package:mangayomi/utils/extension_request.dart'; // GLITCH

import 'dart:collection'; // GLITCH

import 'package:mangayomi/models/chapter.dart'; // GLITCH
import 'package:mangayomi/glitch/repositories/page_translation_cache_glitch.dart'; // GLITCH
import 'package:mangayomi/glitch/services/download_manager/upscaled_image_glitch.dart'; // GLITCH
import 'package:mangayomi/glitch/modules/manga/reader/upscale_status_glitch.dart'; // GLITCH
import 'package:mangayomi/glitch/modules/manga/reader/upscale_glitch.dart'; // GLITCH
import 'package:mangayomi/glitch/services/upscale/upscale_engine_glitch.dart'; // GLITCH
import 'package:material_ui/material_ui.dart'; // GLITCH

import 'dart:math'; // GLITCH

import 'package:mangayomi/glitch/providers/upscale_prefetch_glitch.dart'; // GLITCH

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/modules/manga/reader/mixins/reader_memory_management.dart';
import 'package:mangayomi/modules/manga/reader/u_chap_data_preload.dart';
import 'package:mangayomi/services/reader/tall_image_slices.dart';
import 'package:mangayomi/providers/reader_state_provider.dart';

/// Handles background chapter preloading, evicted archive page reloading,
/// ordered image prefetching, and wide-page splitting for the manga reader.
mixin ReaderPrefetchMixin<T extends ConsumerStatefulWidget>
    on ConsumerState<T>, ReaderMemoryManagement {
  Timer? evictionAndPrefetchDebounce;

  int? get currentPrefetchPageViewIndex;
  bool get isReverseHorizontal;
  bool get isDoublePageActive;

  /// Called once [count] pages were put before the one being read, so it
  /// can be kept in view.
  void onPagesInsertedBeforeCurrent(int count);

  void disposePrefetchMixin() {
    evictionAndPrefetchDebounce?.cancel();
  }

  /// Brings the next pages' files to the disk cache, in reading order, and
  /// notes each page's file path.
  Future<void> prefetchPagesInOrder();

  void schedulePrefetch() {
    evictionAndPrefetchDebounce?.cancel();
    evictionAndPrefetchDebounce = Timer(const Duration(milliseconds: 250), () {
      if (mounted) prefetchPagesInOrder();
    });
  }

  void splitWidePage(int index, double width, double height) {
    if (index < 0 || index >= pages.length) return;
    final page = pages[index];
    if (page.srcRect != null) return;
    if (isDoublePageActive) return;

    final isRTL = isReverseHorizontal;
    final dualPageInvert = ref.read(dualPageInvertStateProvider);
    final shouldInvert = isRTL ^ dualPageInvert;
    final halfWidth = width / 2;

    final Rect firstRect;
    final Rect secondRect;

    if (shouldInvert) {
      firstRect = Rect.fromLTWH(halfWidth, 0, halfWidth, height);
      secondRect = Rect.fromLTWH(0, 0, halfWidth, height);
    } else {
      firstRect = Rect.fromLTWH(0, 0, halfWidth, height);
      secondRect = Rect.fromLTWH(halfWidth, 0, halfWidth, height);
    }

    // The page before the one read is built, and so split, ahead of time:
    // the one read is then one further on.
    final current = currentPrefetchPageViewIndex;
    setState(() {
      preloadManager.replacePage(index, [
        _part(page, firstRect),
        _part(page, secondRect),
      ]);
    });
    if (current != null && index < current) onPagesInsertedBeforeCurrent(1);
  }

  /// Replaces a very tall page, read top to bottom, with slices of it: see
  /// [tallImageSlices].
  void splitTallPage(int index, double width, double height) {
    if (index < 0 || index >= pages.length) return;
    final page = pages[index];
    if (page.srcRect != null) return;
    final slices = tallImageSlices(width, height);
    if (slices.isEmpty) return;
    final parts = [
      for (final slice in slices)
        _part(page, slice)..resolvedFilePath = page.resolvedFilePath,
    ];
    setState(() => preloadManager.replacePage(index, parts));
  }

  UChapDataPreload _part(UChapDataPreload page, Rect rect) =>
      UChapDataPreload(
          page.chapter,
          page.directory,
          page.pageUrl,
          page.isLocale,
          page.archiveImage,
          page.index,
          page.chapterUrlModel,
          page.pageIndex,
          srcRect: rect,
          localImagePath: page.localImagePath,
        )
        ..loadedWidth = rect.width
        ..loadedHeight = rect.height;
}

// GLITCH
class UpscalePrefetchGlitch {
  UpscalePrefetchGlitch({UpscaleEngineGlitch? engine})
    : engine = engine ?? UpscaleEngineGlitch.instance;
  final UpscaleEngineGlitch engine;
  final _paths = <String, Future<void>>{};
  final _jobs = <UpscaleJobGlitch, String>{};
  int _generation = 0;
  int _statusGeneration = 0;
  int _amount = 3;
  int _start = 0;
  int _shown = 1;
  final _resolvedSlots = <int, String?>{};
  final _submittedSlots = <int>{};
  MangaUpscaleModeGlitch? _mode;
  final _slotKeys = <int, String>{};
  final _slotPaths = <int, String>{};
  final _stages = <int, UpscaleStageGlitch>{};

  static Object? _owner;

  bool _publishing = false;

  void dispose() {
    reset();
    if (_owner == this) _owner = null;
  }

  void _publish() {
    if (_owner != this || _publishing) return;
    _publishing = true;
    scheduleMicrotask(() {
      _publishing = false;
      if (_owner == this || _owner == null) {
        upscaleQueueStatusGlitch.value = List.unmodifiable([
          for (final entry in _stages.entries)
            if (entry.key >= _start + _shown) entry.value,
        ]);
      }
    });
  }

  void prepareQueue(
    List<UChapDataPreload> pages,
    int start,
    MangaUpscaleModeGlitch mode, {
    int shown = 1,
  }) {
    reset(cancelActive: _mode != mode);
    _mode = mode;
    _start = start;
    _shown = shown;
    _owner = this;
    final previous = {
      for (final slot in _slotKeys.entries)
        slot.value: (stage: _stages[slot.key], path: _slotPaths[slot.key]),
    };
    _stages.clear();
    _slotPaths.clear();
    _slotKeys.clear();
    if (mode != MangaUpscaleModeGlitch.off) {
      String imageKey(int i) =>
          '${pages[i].chapter?.id}:${pages[i].index ?? i}';
      final images = <String>{};
      final count = _amount + (start >= 0 && start < pages.length ? 1 : 0);
      for (
        var i = max(0, start);
        i < pages.length && _slotKeys.length < count;
        i++
      ) {
        if (!images.add(imageKey(i))) continue;
        final key = pages[i].widgetKey(i);
        final retained = previous[key];
        _slotKeys[i] = key;
        final known = retained?.path ?? pages[i].resolvedFilePath;
        if (known != null) _slotPaths[i] = known;
        _stages[i] =
            retained?.stage ??
            (known != null && engine.isReadySync(known, mode.nativeMode)
                ? UpscaleStageGlitch.ready
                : UpscaleStageGlitch.waiting);
      }
    }
    _publish();
  }

  void _stage(String path, UpscaleStageGlitch stage) {
    for (final entry in _slotPaths.entries) {
      if (entry.value == path) _stages[entry.key] = stage;
    }
    _publish();
  }

  void listenSettings(
    WidgetRef ref,
    int? mangaId,
    Future<void> Function() refresh,
  ) {
    void changed() {
      reset();
      if (ref.context.mounted) unawaited(refresh());
    }

    ref.listenManual(
      effectiveMangaUpscaleProviderGlitch(mangaId),
      (_, _) => changed(),
    );
    ref.listenManual(upscalePrefetchAmountProviderGlitch, (_, _) => changed());
  }

  void reset({bool cancelActive = true}) {
    _generation++;
    final retained = <String>{
      if (!cancelActive)
        for (final entry in _jobs.entries)
          if (!entry.key.cancelled && engine.isRunning(entry.key)) entry.value,
    };
    _paths.removeWhere((path, _) => !retained.contains(path));
    _resolvedSlots.clear();
    _submittedSlots.clear();
    for (final job in _jobs.keys.toList()) {
      if (cancelActive || !engine.isRunning(job)) engine.cancel(job);
    }
    if (cancelActive) {
      _statusGeneration++;
      _slotKeys.clear();
      _slotPaths.clear();
      _stages.clear();
      _publish();
    }
  }

  MangaUpscaleModeGlitch beginSession(WidgetRef ref, int? mangaId) {
    final amount = ref.read(upscalePrefetchAmountProviderGlitch).asData?.value;
    if (amount == null) return MangaUpscaleModeGlitch.off;
    _amount = amount;
    return ref
            .read(effectiveMangaUpscaleProviderGlitch(mangaId))
            .asData
            ?.value ??
        MangaUpscaleModeGlitch.off;
  }

  int aheadFor(int preloadAmount, MangaUpscaleModeGlitch mode) =>
      mode == MangaUpscaleModeGlitch.off
      ? preloadAmount
      : max(
          preloadAmount,
          _slotKeys.isEmpty ? _amount : _slotKeys.keys.last - _start,
        );

  void maybeAdd({
    required int index,
    required int startIdx,
    required String? path,
    required MangaUpscaleModeGlitch mode,
    String? pageKey,
  }) {
    if (mode == MangaUpscaleModeGlitch.off) return;
    if (mode != _mode || startIdx != _start || !_slotKeys.containsKey(index)) {
      return;
    }
    if (pageKey != null && pageKey != _slotKeys[index]) return;
    if (path == null) {
      _resolvedSlots[index] = null;
      _drainResolved();
      return;
    }
    _slotPaths[index] = path;
    unawaited(_checkReady(path, mode.nativeMode, _generation));
    _resolvedSlots[index] = path;
    _drainResolved();
  }

  void failed(int index, {String? pageKey}) {
    if (!_stages.containsKey(index)) return;
    if (pageKey != null && pageKey != _slotKeys[index]) return;
    _resolvedSlots[index] = null;
    _stages[index] = UpscaleStageGlitch.failed;
    _publish();
    _drainResolved();
  }

  void _drainResolved() {
    for (final index in _slotKeys.keys) {
      if (_submittedSlots.contains(index)) continue;
      if (!_resolvedSlots.containsKey(index)) break;
      _submittedSlots.add(index);
      final path = _resolvedSlots[index];
      if (path != null) unawaited(add(path, _mode!.nativeMode));
    }
  }

  Future<void> _checkReady(String path, int mode, int generation) async {
    try {
      final cached = await engine.cachedResult(path, mode);
      if (generation != _generation) return;
      final downloaded =
          cached?.path == null && await isUpscaledImageGlitch(path);
      if (generation != _generation) return;
      if (downloaded || cached?.path != null) {
        _stage(path, UpscaleStageGlitch.ready);
      } else if (cached?.failure != null) {
        _stage(path, UpscaleStageGlitch.failed);
      }
    } catch (_) {}
  }

  Future<void> add(String path, int mode) {
    return _paths.putIfAbsent(path, () {
      final generation = _generation;
      final statusGeneration = _statusGeneration;
      late final Future<void> work;
      work = Future<void>.microtask(() async {
        if (generation != _generation) return;
        do {
          final job = UpscaleJobGlitch(
            background: true,
            onStage: (stage) {
              if (statusGeneration == _statusGeneration) _stage(path, stage);
            },
          );
          _jobs[job] = path;
          try {
            final result = await engine.run(job, path, mode);
            if (statusGeneration != _statusGeneration) return;
            if (job.cancelled) {
              if (!identical(_paths[path], work)) return;
              _stage(path, UpscaleStageGlitch.waiting);
              continue;
            }
            _stage(
              path,
              result != null || job.failure == 'already_upscaled'
                  ? UpscaleStageGlitch.ready
                  : UpscaleStageGlitch.failed,
            );
            return;
          } catch (_) {
            if (statusGeneration == _statusGeneration) {
              _stage(path, UpscaleStageGlitch.failed);
            }
            return;
          } finally {
            engine.cancel(job);
            _jobs.remove(job);
          }
        } while (identical(_paths[path], work));
      });
      return work;
    });
  }
}

// GLITCH
typedef TranslatePageGlitch = Future<List<TranslatedBlockGlitch>> Function(
  String path, {
  required String source,
  required String target,
  String ocr,
  String translator,
  bool compatible,
  bool consistencySummary,
  Chapter? contextChapter,
  int? pageCount,
  String? series,
  String? chapter,
  String? cacheOwner,
  int? page,
  ValueChanged<String>? onStage,
  GlitchRequestCancellation? cancellation,
});

class TranslatePrefetchGlitch {
  TranslatePrefetchGlitch({TranslatePageGlitch? translate})
    : translate = translate ?? translatePageGlitch;
  final TranslatePageGlitch translate;
  int _generation = 0;
  int _amount = 0;
  int _start = 0;
  int _shown = 1;
  PageTranslateSettingGlitch? _setting;
  Locale? _locale;
  final _pending =
      SplayTreeMap<
        int,
        ({
          String path,
          Chapter? contextChapter,
          int? pageCount,
          String? lang,
          String? series,
          String? chapter,
          String? cacheOwner,
          int cacheVersion,
          int? page,
        })
      >();
  final _resolved = <int, String?>{};
  final _stages = SplayTreeMap<int, TranslateStageGlitch>();
  bool _running = false;
  GlitchRequestCancellation? _cancellation;
  int? _active;
  static Object? _owner;

  bool _publishing = false;

  void dispose() {
    reset();
    if (_owner == this) _owner = null;
  }

  void _publish() {
    if (_owner != this || _publishing) return;
    _publishing = true;
    scheduleMicrotask(() {
      _publishing = false;
      if (_owner == this || _owner == null) {
        translateQueueStatusGlitch.value = List.unmodifiable([
          for (final entry in _stages.entries)
            if (entry.key >= _start + _shown) entry.value,
        ]);
      }
    });
  }

  void _stage(int index, TranslateStageGlitch stage) {
    if (!_stages.containsKey(index) || _stages[index] == stage) return;
    _stages[index] = stage;
    _publish();
  }

  bool get active =>
      _amount > 0 && _locale != null && (_setting?.enabled ?? false);

  void configure({
    required int amount,
    required PageTranslateSettingGlitch? setting,
    required Locale locale,
    required int start,
    int shown = 1,
  }) {
    if (!identical(setting, _setting) ||
        locale != _locale ||
        amount != _amount) {
      reset();
    } else {
      final active = _active;
      if (active != null && (active < start || active > start + amount)) {
        _cancellation?.cancel();
        _cancellation = null;
      }
      bool stale(int i) => i <= start || i > start + amount;
      _pending.removeWhere((i, _) => stale(i));
      _resolved.removeWhere((i, _) => stale(i));
      _stages.removeWhere((i, _) => stale(i));
    }
    _owner = this;
    _amount = amount;
    _setting = setting;
    _locale = locale;
    _start = start;
    _shown = shown;
    _publish();
  }

  void beginSession(WidgetRef ref, int start, int? mangaId, {int shown = 1}) {
    final setting = ref
        .read(effectivePageTranslateProviderGlitch(mangaId))
        .asData
        ?.value;
    final blocked =
        setting?.platformTranslator == true &&
        (setting?.translator == PageTranslateSettingGlitch.legacyApple ||
            ref.read(pageTranslateSupportedProviderGlitch).asData?.value !=
                true);
    configure(
      amount:
          ref.read(translatePrefetchAmountProviderGlitch).asData?.value ?? 0,
      setting: blocked ? null : setting,
      locale: ref.read(l10nLocaleStateProvider),
      start: start,
      shown: shown,
    );
  }

  void listenSettings(
    WidgetRef ref,
    int? mangaId,
    Future<void> Function() refresh,
  ) {
    void changed() {
      reset();
      if (ref.context.mounted) unawaited(refresh());
    }

    ref.listenManual(pageTranslateSupportedProviderGlitch, (_, _) => changed());
    ref.listenManual(
      translatePrefetchAmountProviderGlitch,
      (_, _) => changed(),
    );
    ref.listenManual(
      effectivePageTranslateProviderGlitch(mangaId),
      (_, _) => changed(),
    );
  }

  int aheadFor(int ahead) => active ? max(ahead, _amount) : ahead;

  void reset() {
    _generation++;
    final waiting = _waiting;
    if (waiting != null && !waiting.isCompleted) waiting.complete();
    _cancellation?.cancel();
    _cancellation = null;
    _amount = 0;
    _pending.clear();
    _resolved.clear();
    _stages.clear();
    _publish();
  }

  bool _inWindow(int index, int startIdx) =>
      active &&
      startIdx == _start &&
      index > startIdx &&
      index <= startIdx + _amount;

  void skip(int index, {required int startIdx}) {
    if (!_inWindow(index, startIdx) || _resolved.containsKey(index)) return;
    _resolved[index] = null;
    unawaited(_drain());
  }

  bool _earlierResolved(int index) {
    for (var i = _start + 1; i < index; i++) {
      if (!_resolved.containsKey(i)) return false;
    }
    return true;
  }

  void maybeAdd({
    required int index,
    required int startIdx,
    required String? path,
    required UChapDataPreload page,
  }) {
    if (!_inWindow(index, startIdx) || _resolved.containsKey(index)) return;
    _resolved[index] = path;
    if (path == null) {
      unawaited(_drain());
      return;
    }
    final manga = page.chapter?.manga.value;
    _pending[index] = (
      path: path,
      contextChapter: page.chapter,
      pageCount: page.chapterUrlModel?.uChapDataPreload.length,
      lang: manga?.lang,
      series: manga == null ? null : '${manga.source}/${manga.name}',
      chapter: assistantChapterGlitch(page.chapter),
      cacheOwner: pageCacheOwnerGlitch(page.chapter),
      cacheVersion: pageTranslationCacheGlitch.version(
        pageCacheOwnerGlitch(page.chapter),
      ),
      page: page.index,
    );
    _stages[index] = TranslateStageGlitch.waiting;
    _publish();
    unawaited(_drain());
  }

  Completer<void>? _waiting;

  Future<void> _foregroundChanged() async {
    final changed = _waiting = Completer<void>();
    void listener() {
      if (!changed.isCompleted) changed.complete();
    }

    translateForegroundGlitch.addListener(listener);
    try {
      await changed.future;
    } finally {
      translateForegroundGlitch.removeListener(listener);
      _waiting = null;
    }
  }

  Future<void> _drain() async {
    if (_running) return;
    _running = true;
    final generation = _generation;
    try {
      while (_pending.isNotEmpty && generation == _generation) {
        if (translateForegroundGlitch.value > 0) {
          await _foregroundChanged();
          continue;
        }
        final index = _pending.firstKey()!;
        if (!_earlierResolved(index)) break;
        final pending = _pending.remove(index)!;
        if (pending.cacheVersion !=
            pageTranslationCacheGlitch.version(pending.cacheOwner)) {
          _stages.remove(index);
          _publish();
          continue;
        }
        final path = pending.path;
        final setting = _setting!;
        final target = setting.resolvedTarget(_locale!);
        final source = setting.resolvedSource(pending.lang);
        if (source == target) {
          _stage(index, TranslateStageGlitch.ready);
          continue;
        }
        _stage(index, TranslateStageGlitch.preparing);
        try {
          final cancellation = _cancellation = GlitchRequestCancellation();
          _active = index;
          await translate(
            path,
            source: source,
            target: target,
            ocr: setting.ocr,
            translator: setting.translator,
            compatible: setting.compatible,
            consistencySummary: setting.effectiveConsistencySummary,
            contextChapter: pending.contextChapter,
            pageCount: pending.pageCount,
            cancellation: cancellation,
            series: pending.series,
            chapter: pending.chapter,
            cacheOwner: pending.cacheOwner,
            page: pending.page,
            onStage: (stage) {
              if (generation == _generation) {
                _stage(index, translateStageFromGlitch(stage));
              }
            },
          );
          if (generation == _generation) {
            _stage(index, TranslateStageGlitch.ready);
          }
        } catch (_) {
          if (generation == _generation) {
            _stage(index, TranslateStageGlitch.failed);
          }
        } finally {
          _active = null;
          _cancellation = null;
        }
      }
    } finally {
      _running = false;
      if (generation != _generation && _pending.isNotEmpty) {
        unawaited(_drain());
      }
    }
  }
}
