import 'package:mangayomi/glitch/repositories/page_translation_cache_glitch.dart';
import 'package:mangayomi/glitch/utils/locale_glitch.dart';

import 'dart:async';

import 'package:mangayomi/models/chapter.dart';

import 'dart:collection';
import 'dart:math';

import 'package:mangayomi/glitch/services/isolate_service_glitch.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:mangayomi/glitch/services/translate/page_translate_glitch.dart';
import 'package:mangayomi/providers/l10n_providers.dart';

import 'prefetch_amount_glitch.dart';
import 'translate_status_glitch.dart';
import '../../../../modules/manga/reader/u_chap_data_preload.dart';

final translatePrefetchAmountProviderGlitch =
    AsyncNotifierProvider<TranslatePrefetchAmountGlitch, int>(
      TranslatePrefetchAmountGlitch.new,
    );

class TranslatePrefetchAmountGlitch extends PrefetchAmountNotifierGlitch {
  TranslatePrefetchAmountGlitch() : super('glitch_translate_prefetch', 10);
}

class TranslatePrefetchAmountTileGlitch extends StatelessWidget {
  const TranslatePrefetchAmountTileGlitch({super.key});

  @override
  Widget build(BuildContext context) {
    final ko = context.koGlitch;
    return PrefetchAmountTileGlitch(
      provider: translatePrefetchAmountProviderGlitch,
      title: ko ? '미리 번역할 수량' : 'Translate ahead',
      fallback: 10,
    );
  }
}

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

  void _publish() {
    if (_owner != this) return;
    final generation = _generation;
    scheduleMicrotask(() {
      if (_owner == this && generation == _generation) {
        translateQueueStatusGlitch.value = List.unmodifiable([
          for (final entry in _stages.entries)
            if (entry.key >= _start + _shown) entry.value,
        ]);
      }
    });
  }

  void _stage(int index, TranslateStageGlitch stage) {
    if (!_stages.containsKey(index)) return;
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

  Future<void> _foregroundChanged() async {
    final changed = Completer<void>();
    void listener() {
      if (!changed.isCompleted) changed.complete();
    }

    translateForegroundGlitch.addListener(listener);
    try {
      await changed.future;
    } finally {
      translateForegroundGlitch.removeListener(listener);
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
