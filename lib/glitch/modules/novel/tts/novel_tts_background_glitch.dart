import 'dart:async';
import 'dart:io';

import 'package:mangayomi/glitch/utils/locale_glitch.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/glitch/services/media_remote_glitch.dart';
import 'package:mangayomi/glitch/modules/novel/utils/novel_prepared_chapter_glitch.dart';
import 'package:mangayomi/glitch/providers/novel_translation_queue_glitch.dart';
import 'package:mangayomi/glitch/services/cast/cast_foreground_glitch.dart';
import 'package:mangayomi/glitch/services/isolate_service_glitch.dart';
import 'package:mangayomi/glitch/services/translate/novel_translate_glitch.dart';
import 'package:mangayomi/glitch/services/translate/page_translate_glitch.dart';
import 'package:mangayomi/glitch/services/upscale/remote_upscale_glitch.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/modules/novel/tts/novel_tts_service.dart';
import 'package:mangayomi/modules/reader_common/mixins/chapter_controller_mixin.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:mangayomi/services/background_work/background_work.dart';
import 'package:mangayomi/services/background_work/foreground_service.dart';
import 'package:mangayomi/utils/chapter_gaps.dart';

class NovelTtsBackgroundGlitch {
  NovelTtsBackgroundGlitch({
    required this.next,
    required this.html,
    required this.finished,
    required this.started,
  });

  final Chapter? Function(Chapter from) next;
  final Future<String> Function(Chapter chapter) html;
  final void Function(Chapter chapter) finished;
  final void Function(Chapter chapter) started;
  Chapter? chapter;
  int _run = 0;

  Future<String?> advance(Chapter reading) async {
    final run = ++_run;
    final from = chapter ?? reading;
    final target = next(from);
    if (target == null) return null;
    final text = await html(target);
    if (run != _run) return null;
    finished(from);
    chapter = target;
    started(target);
    return text;
  }

  void cancel() => _run++;
}

class NovelTtsSessionGlitch {
  NovelTtsSessionGlitch._();

  static const holder = 'tts';
  static const _task = MethodChannel('com.kodjodevf.mangayomi.background_task');
  static MediaRemoteGlitch? _remote;
  static (String, String)? _shown;
  static Future<String?>? _hold;

  static Stream<bool> _playing() async* {
    final tts = NovelTtsService.instance;
    yield tts.state == TtsState.playing;
    yield* tts.stateStream.map((state) => state == TtsState.playing);
  }

  static void start(String title, String series) {
    if (_shown == (title, series)) return;
    final running = _shown != null;
    _shown = (title, series);
    final tts = NovelTtsService.instance;
    _remote?.close();
    _remote = MediaRemoteGlitch(
      _playing(),
      title: title,
      series: series,
      play: tts.resume,
      pause: tts.pause,
      toggle: () => tts.state == TtsState.playing ? tts.pause() : tts.resume(),
    );
    if (!ForegroundService.isSupported) return;
    final ko = appKoGlitch;
    final heading = ko ? 'TTS 재생 중' : 'TTS playing';
    if (running) {
      ForegroundService.update(
        title: heading,
        text: '$series · $title',
        buttons: const [],
      );
      return;
    }
    ForegroundHoldGlitch.acquire(holder);
    ForegroundService.start(
      channelName: ko ? '백그라운드 작업' : 'Background work',
      title: heading,
      text: '$series · $title',
      buttons: const [],
      callback: backgroundWorkTaskCallback,
    );
  }

  static void stop() {
    release();
    if (_shown == null) return;
    _shown = null;
    _remote?.close();
    _remote = null;
    if (!ForegroundService.isSupported) return;
    if (ForegroundHoldGlitch.release(holder)) return;
    ForegroundService.stop();
  }

  static void hold() {
    release();
    if (!Platform.isIOS) return;
    _hold = _task
        .invokeMethod<String>('begin', {'name': 'Novel TTS'})
        .catchError((Object _) => null);
  }

  static void release() {
    final hold = _hold;
    _hold = null;
    if (hold == null) return;
    unawaited(
      hold.then((identifier) async {
        if (identifier == null) return;
        try {
          await _task.invokeMethod<void>('end', {'identifier': identifier});
        } catch (_) {}
      }),
    );
  }
}

Chapter? novelTtsNextGlitch(ChapterControllerMixin controller) {
  if (!controller.hasNextChapter) return null;
  final target = controller.getNextChapter();
  final manga = controller.getManga();
  final gap =
      (settingsRepository.current.warnMissingChapters ?? true) &&
      missingNumbersBetween(
        manga.name ?? '',
        controller.chapter,
        target,
        manga.chapters,
      ).isNotEmpty;
  return gap ? null : target;
}

Future<String> novelTtsHtmlGlitch(
  ProviderContainer container,
  Chapter chapter,
) async {
  final read = container.read;
  final (html, _) = await read(
    novelChapterContentProviderGlitch(chapter.id!).future,
  );
  final setting = titlePageTranslateGlitch(
    chapter.mangaId == null
        ? null
        : await read(
            pageTranslateOverrideProviderGlitch(chapter.mangaId!).future,
          ),
    await read(pageTranslateProviderGlitch.future),
  );
  final novel = chapter.manga.value;
  final source = setting.resolvedSource(novel?.lang);
  final target = setting.resolvedTarget(read(l10nLocaleStateProvider));
  if (!setting.enabled ||
      !await setting.supportsNovelAndDownloads(container) ||
      source == target) {
    return html;
  }
  final assistant = setting.useAssistant
      ? await read(remoteUpscaleConfigProviderGlitch.future)
      : const RemoteUpscaleConfigGlitch();
  final job = novelTranslationJobGlitch(chapter, source, target);
  final store = read(novelTranslationStoreProviderGlitch);
  final version = job == null
      ? null
      : store.version(job.mangaId, job.chapterId);
  var context = (await novelContextGlitch(
    chapter,
    setting.translator,
    source,
    target,
    assistant.url,
    assistant.token,
    setting.effectiveConsistencySummary,
  )).key;
  final saved = job == null
      ? null
      : await store.read(job, html, context: context);
  if (saved != null) return saved;
  if (setting.platformTranslator &&
      !await canStartAppleNovelGlitch(container, source, target)) {
    return html;
  }
  final translated = await translateNovelHtmlGlitch(
    html,
    url: assistant.url,
    token: assistant.token,
    source: source,
    target: target,
    series: novel == null ? null : '${novel.source}/${novel.name}',
    chapter: chapter.name,
    translator: setting.translator,
    consistencySummary: setting.effectiveConsistencySummary,
    contextChapter: chapter,
    onContext: (value) => context = value,
    cancellation: GlitchRequestCancellation(),
  );
  if (job != null) {
    await store.save(
      job,
      html,
      translated,
      expectedVersion: version,
      context: context,
    );
  }
  return translated;
}
