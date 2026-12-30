import 'package:mangayomi/glitch/utils/locale_glitch.dart';

import 'package:mangayomi/modules/novel/novel_reader_controller_provider.dart';

import 'package:mangayomi/glitch/providers/novel_translation_queue_glitch.dart';

import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/utils/extension_request.dart';
import 'package:mangayomi/glitch/services/translate/ai_api_glitch.dart';
import 'package:mangayomi/glitch/services/translate/novel_translate_glitch.dart';
import 'package:mangayomi/glitch/services/translate/page_translate_glitch.dart';
import 'package:mangayomi/glitch/services/upscale/remote_upscale_glitch.dart';
import 'package:mangayomi/glitch/utils/toast_glitch.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/utils/error_toast.dart';

class NovelTranslateViewGlitch extends ConsumerStatefulWidget {
  const NovelTranslateViewGlitch({
    super.key,
    required this.chapter,
    required this.html,
    required this.builder,
    this.background = false,
    this.cacheOnly = false,
    this.onReady,
  });
  final bool background;
  final bool cacheOnly;
  final void Function(bool ready, Object? error)? onReady;
  final Chapter chapter;
  final String? html;
  final Widget Function(String? html) builder;

  @override
  ConsumerState<NovelTranslateViewGlitch> createState() =>
      _NovelTranslateViewGlitchState();
}

class _NovelTranslateViewGlitchState
    extends ConsumerState<NovelTranslateViewGlitch> {
  Object? _requested;
  Object? _cachedKey;
  String? _translated;
  GlitchRequestCancellation? _cancellation;
  VoidCallback? _dismiss;
  bool _cleared = false;
  Object? _failure;

  @override
  void didUpdateWidget(covariant NovelTranslateViewGlitch oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.chapter.id != widget.chapter.id) _cleared = false;
    if (oldWidget.cacheOnly != widget.cacheOnly) {
      _requested = null;
      _cachedKey = null;
      _failure = null;
    }
  }

  void _cancel() {
    _cancellation?.cancel();
    _cancellation = null;
    _dismiss?.call();
    _dismiss = null;
  }

  @override
  void dispose() {
    _cancel();
    super.dispose();
  }

  bool _consistencySummary = false;
  String _translator = PageTranslateSettingGlitch.translatorAssistant;

  Future<void> _start(
    Object key,
    String html,
    RemoteUpscaleConfigGlitch assistant,
    String source,
    String target,
    bool queued,
  ) async {
    if (!mounted || _requested != key) return;
    final cancel = _cancellation = GlitchRequestCancellation();
    final ko = context.koGlitch;
    try {
      final job = novelTranslationJobGlitch(widget.chapter, source, target);
      final store = ref.read(novelTranslationStoreProviderGlitch);
      final cacheVersion = job == null
          ? null
          : store.version(job.mangaId, job.chapterId);
      var translationContext = (await novelContextGlitch(
        widget.chapter,
        _translator,
        source,
        target,
        assistant.url,
        assistant.token,
        _consistencySummary,
        network: !widget.cacheOnly,
      )).key;
      final saved = job == null
          ? null
          : await store.read(job, html, context: translationContext);
      cancel.throwIfCancelled();
      if (saved != null) {
        if (mounted && _requested == key) {
          setState(() {
            _cachedKey = key;
            _translated = saved;
            _remember(key, saved);
          });
        }
        return;
      }
      if (widget.cacheOnly) return;
      if (_translator == PageTranslateSettingGlitch.translatorPlatform &&
          !await canStartAppleNovelGlitch(
            ref.container,
            source,
            target,
            queued: queued,
          )) {
        return;
      }
      cancel.throwIfCancelled();
      if (_translator == PageTranslateSettingGlitch.translatorAssistant &&
          assistant.url.trim().isEmpty) {
        throw HttpException(
          ko
              ? '더보기에서 글리치 어시스턴트 주소를 설정해야 합니다.'
              : 'Set the Glitch Assistant address in More.',
        );
      }
      if (!mounted) return;
      if (!widget.background) {
        _dismiss = botToast(
          ko ? '소설 번역 중' : 'Translating novel',
          leading: toastSpinnerGlitch(context),
          second: 86400,
        );
      }
      final novel = widget.chapter.manga.value;
      final translated = await translateNovelHtmlGlitch(
        html,
        url: assistant.url,
        token: assistant.token,
        source: source,
        target: target,
        series: novel == null ? null : '${novel.source}/${novel.name}',
        chapter: widget.chapter.name,
        translator: _translator,
        consistencySummary: _consistencySummary,
        contextChapter: widget.chapter,
        onContext: (value) => translationContext = value,
        cancellation: cancel,
      );
      if (!mounted || _requested != key || !identical(_cancellation, cancel)) {
        return;
      }
      if (job != null) {
        if (!await store.save(
          job,
          html,
          translated,
          expectedVersion: cacheVersion,
          context: translationContext,
        )) {
          return;
        }
        if (!mounted ||
            _requested != key ||
            !identical(_cancellation, cancel)) {
          return;
        }
      }
      setState(() {
        _cachedKey = key;
        _translated = translated;
        _remember(key, translated);
      });
    } catch (error, stack) {
      if (!mounted || !identical(_cancellation, cancel) || _requested != key) {
        return;
      }
      setState(() => _failure = error);
      _dismiss?.call();
      _dismiss = null;
      final message =
          aiApiErrorTextGlitch(error, ko: ko) ??
          switch (error) {
            HttpException(message: 'unavailable') =>
              ko ? '글리치 어시스턴트에 소설 번역 모델을 설치해야 합니다.' : 'Install the selected novel translation model on Glitch Assistant.',
            HttpException(message: 'assistant_update_required') =>
              ko ? '글리치 어시스턴트를 업데이트해야 합니다.' : 'Update Glitch Assistant.',
            _ => '$error',
          };
      if (!widget.background) {
        toastError(
          '${ko ? '소설 번역 실패' : 'Novel translation failed'}: $message',
          stack: stack,
          source: 'novel_translate',
        );
      }
    } finally {
      if (identical(_cancellation, cancel)) _cancel();
    }
  }

  void _remember(Object key, String html) {
    if (!widget.background) return;
    ref
        .read(novelPreparedChapterProviderGlitch)
        .saveTranslation(key, html, chapterId: widget.chapter.id!);
  }

  @override
  Widget build(BuildContext context) {
    final prepared = ref.watch(novelPreparedChapterProviderGlitch);
    final mangaId = widget.chapter.mangaId;
    final chapterId = widget.chapter.id;
    final cacheVersion = mangaId == null || chapterId == null
        ? null
        : ref.watch(
            novelTranslationCacheVersionProviderGlitch((mangaId, chapterId)),
          );
    if (mangaId != null && chapterId != null) {
      ref.listen(
        novelTranslationCacheVersionProviderGlitch((mangaId, chapterId)),
        (before, after) {
          if (before == null || before == after) return;
          _cancel();
          prepared.clearTranslation();
          setState(() {
            _cleared = true;
            _requested = null;
            _cachedKey = null;
            _translated = null;
          });
        },
      );
    }
    final settingState = ref.watch(
      effectivePageTranslateProviderGlitch(widget.chapter.mangaId),
    );
    final setting = settingState.asData?.value;
    final assistantState = setting?.useAssistant == true
        ? ref.watch(remoteUpscaleConfigProviderGlitch)
        : const AsyncData(RemoteUpscaleConfigGlitch());
    final assistant = assistantState.asData?.value;
    final html = widget.html;
    if (setting?.enabled != true) _cleared = false;
    final source = setting?.resolvedSource(widget.chapter.manga.value?.lang);
    final target = setting?.resolvedTarget(Localizations.localeOf(context));
    final platform = setting?.platformTranslator == true;
    final support = platform
        ? ref.watch(appleDefaultTranslationProviderGlitch)
        : const AsyncData(true);
    final supported = support.asData?.value == true;
    final running = ref.watch(
      novelTranslationQueueProviderGlitch.select(
        (state) => state.asData?.value
            .where(
              (job) =>
                  job.chapterId == widget.chapter.id &&
                  job.source == source &&
                  job.target == target &&
                  job.error == null &&
                  !job.finished,
            )
            .firstOrNull
            ?.running,
      ),
    );
    final queued = running != null;
    final ai = ref.watch(aiApiProviderGlitch);
    _translator = setting?.translator ?? _translator;
    _consistencySummary = setting?.effectiveConsistencySummary ?? false;
    final key =
        html != null &&
            setting?.enabled == true &&
            (setting?.cloudTranslator != true || ai.hasValue) &&
            supported &&
            assistant != null &&
            source != target &&
            !_cleared &&
            (!queued || platform && running == false)
        ? (
            queued,
            widget.chapter.id,
            html,
            assistant.url,
            assistant.token,
            source,
            target,
            cacheVersion,
            _translator,
            _consistencySummary,
            setting?.cloudTranslator == true
                ? aiApiTranslateContextGlitch(
                    ai.requireValue,
                    _translator,
                    ai.requireValue.novelInstructions,
                  )
                : null,
          )
        : null;
    final ready = key == null ? null : prepared.translationFor(key);
    if (ready != null) {
      _cachedKey = key;
      _translated = ready;
    }
    if (_requested != key) {
      _cancel();
      _failure = null;
      _requested = key;
      if (key != null && (_cachedKey != key || !widget.cacheOnly)) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          unawaited(_start(key, html!, assistant!, source!, target!, queued));
        });
      }
    }
    final needsTranslation =
        setting?.enabled == true && supported && source != target && !_cleared;
    widget.onReady?.call(
      !widget.cacheOnly &&
          setting != null &&
          !support.isLoading &&
          (!needsTranslation || (key != null && key == _cachedKey)),
      _failure ??
          settingState.error ??
          support.error ??
          (needsTranslation
              ? assistantState.error ??
                    (setting?.cloudTranslator == true ? ai.error : null)
              : null),
    );
    return widget.builder(
      key != null && key == _cachedKey ? _translated : html,
    );
  }
}
