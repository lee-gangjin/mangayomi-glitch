import 'package:collection/collection.dart';
import 'package:mangayomi/repositories/manga_repository.dart';
import 'package:flutter/foundation.dart';
import 'package:mangayomi/glitch/services/translate/page_translate_glitch.dart';
import 'package:mangayomi/models/download.dart';
import 'package:mangayomi/glitch/services/translate/novel_translation_runtime_glitch.dart';
import 'package:mangayomi/modules/more/settings/downloads/providers/downloads_state_provider.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/repositories/download_repository.dart';

import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/glitch/repositories/novel_translation_store_glitch.dart';
import 'package:mangayomi/glitch/services/isolate_service_glitch.dart';
import 'package:mangayomi/glitch/services/translate/ai_api_glitch.dart';
import 'package:mangayomi/glitch/services/translate/novel_translate_glitch.dart';
import 'package:mangayomi/glitch/services/upscale/remote_upscale_glitch.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/repositories/chapter_repository.dart';
import 'package:mangayomi/repositories/db_write_queue.dart';
import 'package:mangayomi/glitch/services/download_manager/download_dispatcher_glitch.dart';
import 'package:mangayomi/services/get_html_content.dart';
import 'package:mangayomi/utils/log/logger.dart';

final novelTranslationStoreProviderGlitch = Provider(
  (ref) => novelTranslationStoreGlitch,
);
final novelTranslationCacheVersionProviderGlitch = Provider.autoDispose
    .family<int, (int, int)>((ref, ids) {
      final store = ref.watch(novelTranslationStoreProviderGlitch);
      final version = store.version(ids.$1, ids.$2);
      void changed() {
        if (store.version(ids.$1, ids.$2) != version) ref.invalidateSelf();
      }

      store.addListener(changed);
      ref.onDispose(() => store.removeListener(changed));
      return version;
    });
final novelTranslationRuntimeProviderGlitch = Provider(
  (ref) => NovelTranslationRuntimeGlitch(),
);

Future<bool> canStartAppleNovelGlitch(
  ProviderContainer container,
  String source,
  String target, {
  bool queued = false,
}) async {
  if (!queued) {
    final runtime = container.read(novelTranslationRuntimeProviderGlitch);
    if (!runtime.ios ||
        downloadNetworkReady(
          await runtime.network(),
          container.read(onlyOnWifiStateProvider),
        )) {
      return true;
    }
  }
  return translationInstalledGlitch(source, target);
}

final novelTranslationQueueProviderGlitch =
    AsyncNotifierProvider<
      NovelTranslationQueueGlitch,
      List<NovelTranslationJobGlitch>
    >(NovelTranslationQueueGlitch.new);

class NovelTranslationQueueGlitch
    extends AsyncNotifier<List<NovelTranslationJobGlitch>> {
  final _writes = DbWriteQueue();
  final _syncs = DbWriteQueue();
  Future<void>? _downloadSync;
  List<Download>? _pendingDownloads;
  late DownloadDispatcher _dispatcher;
  GlitchRequestCancellation? _cancel;
  int? _active;
  bool _disposed = false;
  bool _foreground = true;
  Timer? _runtimeTimer;
  Future<void>? _runtimeCheck;
  bool _allowed = true;
  late NovelTranslationRuntimeGlitch _runtime;

  @override
  Future<List<NovelTranslationJobGlitch>> build() async {
    _runtime = ref.read(novelTranslationRuntimeProviderGlitch);
    _foreground = _isForeground(WidgetsBinding.instance.lifecycleState);
    final listener = AppLifecycleListener(
      onStateChange: (value) {
        _foreground = _isForeground(value);
        if (_foreground) {
          _runtime.resume();
          _dispatcher.wake(retry: true);
        }
        unawaited(_checkRuntime());
      },
    );
    _dispatcher = DownloadDispatcher(
      limit: 1,
      allowed: () async {
        await _checkRuntime();
        return !_disposed && _allowed;
      },
      load: () async => (await future)
          .where((j) => j.error == null && !j.finished)
          .map((j) => j.chapterId)
          .toList(),
      run: _run,
      onError: (error, stack) => AppLogger.log(
        'Novel translation queue: $error',
        logLevel: LogLevel.error,
      ),
    );
    ref.onDispose(() {
      _disposed = true;
      _cancel?.cancel();
      listener.dispose();
      _dispatcher.close();
      _pendingDownloads = null;
      _runtimeTimer?.cancel();
      unawaited(_runtime.close());
    });
    final jobs = await ref
        .read(novelTranslationStoreProviderGlitch)
        .loadQueue();
    final downloads = downloadRepository.watchDownloadedNovelsGlitch().listen((
      rows,
    ) {
      unawaited(
        _scheduleDownloads(rows).catchError((Object error) {
          AppLogger.log(
            'Novel translation download scan: $error',
            logLevel: LogLevel.error,
          );
        }),
      );
    });
    ref.onDispose(() => unawaited(downloads.cancel()));
    Timer.run(() {
      if (!_disposed) _dispatcher.wake();
    });
    return jobs;
  }

  bool _isForeground(AppLifecycleState? value) =>
      value == null ||
      value == AppLifecycleState.resumed ||
      (_runtime.ios && value == AppLifecycleState.inactive);

  Future<void> _checkRuntime() => _runtimeCheck ??= _refreshRuntime()
      .whenComplete(() => _runtimeCheck = null);

  Future<void> _refreshRuntime() async {
    if (_disposed || !state.hasValue) return;
    final remaining = state.requireValue
        .where((j) => !j.finished && j.error == null)
        .length;
    final foreground = _foreground;
    final allowed = await _runtime.check(
      remaining: remaining,
      foreground: foreground,
      wifiOnly:
          (Platform.isIOS || Platform.isAndroid) &&
          ref.read(onlyOnWifiStateProvider),
    );
    if (_disposed) return;
    if (foreground != _foreground ||
        remaining !=
            state.requireValue
                .where((j) => !j.finished && j.error == null)
                .length) {
      return _refreshRuntime();
    }
    final changed = _allowed != allowed;
    _allowed = allowed;
    if (!allowed) _cancel?.cancel();
    if (changed && allowed) _dispatcher.wake(retry: true);
    _runtimeTimer?.cancel();
    _runtimeTimer =
        !state.requireValue.any((j) => !j.finished && j.error == null)
        ? null
        : Timer(const Duration(seconds: 1), () => unawaited(_checkRuntime()));
  }

  Future<void> prepareDownloaded() async {
    await _scheduleDownloads(
      await downloadRepository.watchDownloadedNovelsGlitch().first,
    );
    await _checkRuntime();
  }

  Future<void> _scheduleDownloads(List<Download> rows) {
    _pendingDownloads = rows;
    return _downloadSync ??= _syncs
        .run(() async {
          while (!_disposed && _pendingDownloads != null) {
            final latest = _pendingDownloads!;
            _pendingDownloads = null;
            await _syncDownloads(latest);
          }
        })
        .whenComplete(() => _downloadSync = null);
  }

  Future<void> _syncDownloads(List<Download> rows) async {
    await future;
    if (_disposed) return;
    final ids = rows.map((d) => d.id).toSet();
    if (_active != null && !ids.contains(_active)) _cancel?.cancel();
    final additions = <NovelTranslationJobGlitch>[];
    final settings = <int, PageTranslateSettingGlitch>{};
    final current = {for (final j in state.requireValue) j.chapterId: j};
    for (final chunk in rows.slices(128)) {
      final chapters = {
        for (final chapter in chapterRepository.getAllByIds(
          chunk.map((row) => row.id!).toList(),
        ))
          ?chapter?.id: chapter!,
      };
      final mangas = {
        for (final manga in mangaRepository.getAllByIds(
          chapters.values.map((c) => c.mangaId).nonNulls.toSet().toList(),
        ))
          ?manga?.id: manga!,
      };
      for (final row in chunk) {
        if (_disposed) return;
        final chapter = chapters[row.id];
        final manga = mangas[chapter?.mangaId];
        if (chapter == null || manga?.id == null) continue;
        final setting = settings[manga!.id!] ??= titlePageTranslateGlitch(
          await ref.read(pageTranslateOverrideProviderGlitch(manga.id!).future),
          await ref.read(pageTranslateProviderGlitch.future),
        );
        if (!setting.enabled) continue;
        final supported = await setting.supportsNovelAndDownloads(
          ref.container,
        );
        if (_disposed) return;
        if (!supported) {
          final job = current[row.id];
          if (job != null &&
              !job.finished &&
              translationRejectionGlitch(job.error) == null) {
            ids.remove(row.id);
          }
          continue;
        }
        final source = setting.resolvedSource(manga.lang);
        final target = setting.resolvedTarget(
          ref.read(l10nLocaleStateProvider),
        );
        if (source == target) continue;
        final job = NovelTranslationJobGlitch.forChapter(
          chapter,
          manga,
          source,
          target,
          generation: row.generation,
        );
        if (current[job.chapterId]?.sameTask(job) == true) continue;
        additions.add(job);
      }
      await Future<void>.delayed(Duration.zero);
      if (_pendingDownloads != null) return;
    }
    if (_disposed) return;
    final replaced = additions.map((j) => j.chapterId).toSet();
    if (replaced.contains(_active)) _cancel?.cancel();
    await _edit(
      (jobs) => [
        ...jobs.where(
          (j) => ids.contains(j.chapterId) && !replaced.contains(j.chapterId),
        ),
        ...additions,
      ],
    );
    _dispatcher.wake(retry: true);
  }

  Future<void> _edit(
    List<NovelTranslationJobGlitch> Function(List<NovelTranslationJobGlitch>)
    change,
  ) => _writes.run(() async {
    await future;
    if (_disposed) return;
    final jobs = change(state.requireValue);
    if (listEquals(jobs, state.requireValue)) return;
    await ref.read(novelTranslationStoreProviderGlitch).saveQueue(jobs);
    if (!_disposed) state = AsyncData(jobs);
    unawaited(_checkRuntime());
  });

  Future<void> enqueue(NovelTranslationJobGlitch job) async {
    _runtime.resume();
    if (_active == job.chapterId) _cancel?.cancel();
    await _edit(
      (jobs) => [
        ...jobs.where((j) => j.chapterId != job.chapterId),
        job.withError(null),
      ],
    );
    _dispatcher.retry(job.chapterId);
  }

  Future<void> cancel(int id) async {
    if (_active == id) _cancel?.cancel();
    await _edit(
      (jobs) => [
        for (final j in jobs)
          if (j.chapterId == id)
            j.withError('cancelled', finished: true)
          else
            j,
      ],
    );
  }

  Future<void> clearCache({int? mangaId, int? chapterId}) =>
      _syncs.run(() async {
        if (chapterId != null && mangaId == null) {
          throw ArgumentError('mangaId is required for a chapter');
        }
        final jobs = await future;
        if (jobs.any(
          (j) =>
              j.chapterId == _active &&
              (mangaId == null || j.mangaId == mangaId) &&
              (chapterId == null || j.chapterId == chapterId),
        )) {
          _cancel?.cancel();
        }
        await _edit(
          (jobs) => [
            for (final job in jobs)
              if ((mangaId == null || job.mangaId == mangaId) &&
                  (chapterId == null || job.chapterId == chapterId))
                job.withError('cancelled', finished: true)
              else
                job,
          ],
        );
        final store = ref.read(novelTranslationStoreProviderGlitch);
        if (mangaId != null && chapterId != null) {
          await store.removeChapter(mangaId, chapterId);
        } else {
          await store.clear(mangaId: mangaId);
        }
      });

  Future<void> _run(int id) async {
    final jobs = await future;
    final job = jobs
        .where((j) => j.chapterId == id && j.error == null && !j.finished)
        .firstOrNull;
    if (job == null || _disposed) return;
    final cancellation = _cancel = GlitchRequestCancellation();
    final store = ref.read(novelTranslationStoreProviderGlitch);
    final cacheVersion = store.version(job.mangaId, job.chapterId);
    _active = id;
    ProviderSubscription<AsyncValue<PageTranslateSettingGlitch>>?
    settingsSubscription;
    try {
      await _edit(
        (jobs) => [
          for (final j in jobs)
            if (j.sameTask(job)) j.withError(null, running: true) else j,
        ],
      );
      if (downloadRepository.getById(id)?.isDownload != true ||
          downloadRepository.getById(id)?.generation != job.generation) {
        return;
      }
      final chapter = await chapterRepository.findById(id);
      if (chapter == null) throw const HttpException('Chapter was removed');
      if (!chapter.manga.isLoaded) await chapter.manga.load();
      final manga = chapter.manga.value;
      if (manga == null ||
          manga.itemType != ItemType.novel ||
          manga.id != job.mangaId ||
          NovelTranslationJobGlitch.chapterIdentity(chapter, manga) !=
              job.identity) {
        throw const HttpException('Chapter changed; add it again');
      }
      final override = await ref.read(
        pageTranslateOverrideProviderGlitch(job.mangaId).future,
      );
      final setting = titlePageTranslateGlitch(
        override,
        await ref.read(pageTranslateProviderGlitch.future),
      );
      if (!setting.enabled ||
          !await setting.supportsNovelAndDownloads(ref.container)) {
        await cancel(id);
        return;
      }
      final locale = ref.read(l10nLocaleStateProvider);
      final source = setting.resolvedSource(manga.lang);
      final target = setting.resolvedTarget(locale);
      if (source == target) {
        await cancel(id);
        return;
      }
      if (source != job.source || target != job.target) {
        await enqueue(
          NovelTranslationJobGlitch.forChapter(
            chapter,
            manga,
            source,
            target,
            generation: job.generation,
          ),
        );
        return;
      }
      settingsSubscription = ref.container.listen(
        effectivePageTranslateProviderGlitch(job.mangaId),
        (_, next) {
          final value = next.asData?.value;
          if (value != null &&
              (!value.enabled ||
                  value.translator != setting.translator ||
                  value.effectiveConsistencySummary !=
                      setting.effectiveConsistencySummary ||
                  value.resolvedSource(manga.lang) != source ||
                  value.resolvedTarget(locale) != target)) {
            cancellation.cancel();
            _dispatcher.retry(id);
          }
        },
      );
      final assistant = setting.useAssistant
          ? await ref.read(remoteUpscaleConfigProviderGlitch.future)
          : const RemoteUpscaleConfigGlitch();
      if (setting.useAssistant && assistant.url.trim().isEmpty) {
        throw const HttpException('Set the Glitch Assistant address');
      }
      final (html, _) = await ref
          .read(getHtmlContentProvider(chapter: chapter).future)
          .timeout(const Duration(seconds: 60));
      cancellation.throwIfCancelled();
      var translationContext = (await novelContextGlitch(
        chapter,
        setting.translator,
        job.source,
        job.target,
        assistant.url,
        assistant.token,
        setting.effectiveConsistencySummary,
      )).key;
      if (await store.read(job, html, context: translationContext) == null) {
        final translated = await translateNovelHtmlGlitch(
          html,
          url: assistant.url,
          token: assistant.token,
          source: job.source,
          target: job.target,
          series: '${manga.source}/${manga.name}',
          chapter: chapter.name,
          jobIdentity: job.identity,
          translator: setting.translator,
          consistencySummary: setting.effectiveConsistencySummary,
          contextChapter: chapter,
          onContext: (value) => translationContext = value,
          cancellation: cancellation,
        );
        cancellation.throwIfCancelled();
        if (downloadRepository.getById(id)?.isDownload != true ||
            downloadRepository.getById(id)?.generation != job.generation) {
          throw const GlitchRequestCancelled();
        }
        if (!await store.save(
          job,
          html,
          translated,
          expectedVersion: cacheVersion,
          context: translationContext,
        )) {
          throw const GlitchRequestCancelled();
        }
        if (downloadRepository.getById(id)?.isDownload != true ||
            downloadRepository.getById(id)?.generation != job.generation) {
          await store.remove(job);
          throw const GlitchRequestCancelled();
        }
      }
      cancellation.throwIfCancelled();
      await _edit(
        (jobs) => [
          for (final j in jobs)
            if (j.sameTask(job)) j.withError(null, finished: true) else j,
        ],
      );
    } catch (error) {
      if (!_disposed) {
        await _edit(
          (jobs) => [
            for (final j in jobs)
              if (j.sameTask(job) && !j.finished)
                j.withError(error is GlitchRequestCancelled ? null : '$error')
              else
                j,
          ],
        );
      }
    } finally {
      settingsSubscription?.close();
      _active = null;
      if (identical(_cancel, cancellation)) _cancel = null;
    }
  }
}

NovelTranslationJobGlitch? novelTranslationJobGlitch(
  Chapter chapter,
  String source,
  String target,
) {
  final manga = chapter.manga.value;
  if (chapter.id == null || manga?.id == null || source == target) return null;
  return NovelTranslationJobGlitch.forChapter(chapter, manga!, source, target);
}
