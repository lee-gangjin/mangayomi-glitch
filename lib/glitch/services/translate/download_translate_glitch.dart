import 'package:mangayomi/glitch/services/translate/assistant_context_glitch.dart';
import 'package:mangayomi/glitch/services/translate/delegated_image_glitch.dart';
import 'package:mangayomi/glitch/repositories/page_translation_cache_glitch.dart';

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:mangayomi/glitch/services/atomic_json_glitch.dart';
import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/widgets.dart';
import 'package:mangayomi/glitch/services/translate/novel_translation_runtime_glitch.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:mangayomi/glitch/providers/download_translate_setting_glitch.dart';
import 'package:mangayomi/glitch/services/isolate_service_glitch.dart';
import 'package:mangayomi/glitch/services/reader/reading_session_glitch.dart';
import 'package:mangayomi/glitch/services/translate/ai_api_glitch.dart';
import 'package:mangayomi/glitch/services/translate/page_translate_glitch.dart';
import 'package:mangayomi/glitch/services/upscale/remote_upscale_glitch.dart';
import 'package:mangayomi/glitch/services/upscale/upscale_glitch.dart'
    show titleReaderSettingsChangedGlitch;
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/download.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/repositories/download_repository.dart';
import 'package:mangayomi/repositories/db_write_queue.dart';
import 'package:mangayomi/services/archive_reader/providers/archive_reader_providers.dart';
import 'package:mangayomi/services/downloaded_chapter.dart';
import 'package:mangayomi/utils/downloaded_page_file.dart';
import 'package:mangayomi/utils/log/logger.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

typedef DownloadTranslatePageGlitch = Future<Object?> Function(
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
  GlitchRequestCancellation? cancellation,
});

typedef ArchivePagesGlitch = ({
  List<Uint8List? Function()> pages,
  Future<void> Function() close,
});

Future<void> translateDownloadedChapterGlitch({
  required Chapter chapter,
  required DownloadedChapter downloaded,
  required PageTranslateSettingGlitch setting,
  required Locale locale,
  required Future<ArchivePagesGlitch> Function(String path) archivePages,
  required DownloadTranslatePageGlitch translate,
  GlitchRequestCancellation? cancellation,
  Future<bool> Function()? allowed,
  bool delegatedOnly = false,
}) async {
  final manga = chapter.manga.value;
  final source = setting.resolvedSource(manga?.lang);
  final target = setting.resolvedTarget(locale);
  if (source == target) return;
  final archive = downloaded.archive;
  final opened = archive == null ? null : await archivePages(archive.path);
  Directory? temporary;
  try {
    if (archive != null) {
      temporary = await Directory.systemTemp.createTemp(
        'glitch_download_translate_',
      );
    }
    final pages = opened?.pages ?? const <Uint8List? Function()>[];
    final count = archive == null ? downloaded.pageCount : pages.length;
    if (count == 0) throw const FormatException('missing_pages');
    final id = chapter.id;
    void progress(int done) {
      cancellation?.throwIfCancelled();
      if (id != null) {
        downloadTranslateStateGlitch(
          id,
          DownloadTranslateStateGlitch.running,
          done: done,
          total: count,
        );
      }
    }

    for (var i = 0; i < count; i++) {
      progress(i);
      if (allowed != null && !await allowed()) {
        throw const GlitchRequestCancelled();
      }
      cancellation?.throwIfCancelled();
      final bytes = archive == null ? null : pages[i]();
      final file = archive == null
          ? await findDownloadedPageFileAsync(downloaded.pagesDirectory!, i)
          : bytes == null
          ? null
          : await File('${temporary!.path}/$i${detectImageExtension(bytes)}')
                .writeAsBytes(bytes);
      if (file == null) {
        throw FileSystemException('Missing downloaded page $i', archive?.path);
      }
      final path = file.path;
      try {
        if (delegatedOnly) {
          final config = RemoteUpscaleConfigStoreGlitch.current;
          final live = await assistantContextHealthGlitch(
            config.url,
            config.token,
          );
          final health = live.isEmpty
              ? await assistantCacheHealthGlitch(config.url, config.token)
              : live;
          final result = await delegatedPageGlitch(
            chapter,
            setting,
            source,
            target,
            '${manga?.source}/${manga?.name}',
            assistantChapterGlitch(chapter),
            i,
            config,
            health,
            cancellation ?? GlitchRequestCancellation(),
            cacheOnly: live.isEmpty,
            pageCount: count,
            digest: (await sha256.bind(file.openRead()).first).toString(),
          );
          if (result == null) {
            throw const HttpException('delegated_translation_unavailable');
          }
          continue;
        }
        await translate(
          path,
          source: source,
          target: target,
          ocr: setting.ocr,
          translator: setting.translator,
          compatible: setting.compatible,
          consistencySummary: setting.effectiveConsistencySummary,
          contextChapter: chapter,
          pageCount: count,
          series: manga == null ? null : '${manga.source}/${manga.name}',
          chapter: assistantChapterGlitch(chapter),
          cacheOwner: pageCacheOwnerGlitch(chapter),
          page: i,
          cancellation: cancellation,
        );
      } on HttpException catch (error) {
        if (error.message != 'no_text_regions') rethrow;
      } finally {
        if (archive != null) {
          await file.delete();
        }
      }
    }
    progress(count);
  } finally {
    try {
      await opened?.close();
    } finally {
      await temporary?.delete(recursive: true);
    }
  }
}

Future<ArchivePagesGlitch> zipPagesGlitch(String path) async {
  final input = InputFileStream(path);
  try {
    final files =
        ZipDecoder()
            .decodeStream(input)
            .files
            .where(
              (file) =>
                  file.isFile &&
                  !p.basename(file.name).startsWith('.') &&
                  isRecognizedImageFile(file.name),
            )
            .toList()
          // ignore: invalid_use_of_visible_for_testing_member
          ..sort((a, b) => compareArchiveReaderPaths(a.name, b.name));
    return (
      pages: [
        for (final file in files)
          () {
            final bytes = file.readBytes();
            file.clear();
            return bytes;
          },
      ],
      close: input.close,
    );
  } catch (_) {
    await input.close();
    rethrow;
  }
}

Future<String> downloadTranslationContextGlitch(
  PageTranslateSettingGlitch setting, {
  bool cachedOnly = false,
}) async {
  final config = setting.usesAssistant
      ? await RemoteUpscaleConfigStoreGlitch.read()
      : null;
  if (config != null && config.url.trim().isEmpty) {
    throw const HttpException('assistant_address_missing');
  }
  var health = <String, dynamic>{};
  if (setting.useAssistant) {
    if (!cachedOnly) {
      health = await assistantContextHealthGlitch(config!.url, config.token);
    }
    if (health.isEmpty) {
      health = await assistantCacheHealthGlitch(config!.url, config.token);
    }
  }
  if (setting.cloudTranslator) await aiApiSettingGlitch.load();
  return sha256
      .convert(
        utf8.encode(
          jsonEncode([
            setting.translator,
            await pageOcrEngineGlitch(setting.ocr),
            if (config != null)
              assistantProviderContextGlitch(
                config.url,
                config.token,
                health,
                null,
              ),
            if (setting.useAssistant) assistantSummaryModelGlitch(health),
            if (setting.cloudTranslator)
              cloudPageContextGlitch(
                aiApiSettingGlitch.current,
                setting.translator,
                await AiApiKeysGlitch.read(setting.translator),
              ),
          ]),
        ),
      )
      .toString();
}

String downloadTranslationMarkerNameGlitch(
  int chapterId, {
  required String source,
  required String target,
  required String ocr,
  required String assistant,
  bool compatible = false,
  bool consistencySummary = false,
}) => md5
    .convert(
      utf8.encode(
        '$chapterId|$source|$target|$ocr|$assistant${compatible ? '|plain-v1' : ''}${consistencySummary && !compatible ? '|summary-v2' : ''}',
      ),
    )
    .toString();

Future<File> downloadTranslationMarkerGlitch(
  int chapterId, {
  required String source,
  required String target,
  required String ocr,
  required String assistant,
  bool compatible = false,
  bool consistencySummary = false,
}) async => File(
  '${(await getApplicationSupportDirectory()).path}/glitch_translate/'
  'chapters-v2/${downloadTranslationMarkerNameGlitch(chapterId, source: source, target: target, ocr: ocr, assistant: assistant, compatible: compatible, consistencySummary: consistencySummary)}',
);

enum DownloadTranslateStateGlitch { queued, running, paused, failed }

typedef DownloadTranslateProgressGlitch = ({
  DownloadTranslateStateGlitch state,
  int done,
  int total,
  String? error,
});

final downloadTranslateStatesGlitch =
    ValueNotifier<Map<int, DownloadTranslateProgressGlitch>>(const {});

final downloadTranslateOwnersGlitch = <int, GlitchRequestCancellation>{};

final downloadTranslateJobsGlitch =
    <int, ({void Function() cancel, void Function()? retry})>{};

final downloadTranslationMarkedGlitch = ValueNotifier<int>(0);

void downloadTranslateStateGlitch(
  int chapterId,
  DownloadTranslateStateGlitch? state, {
  int? done,
  int? total,
  Object? error,
}) {
  final states = {...downloadTranslateStatesGlitch.value};
  if (state == null) {
    states.remove(chapterId);
    downloadTranslateJobsGlitch.remove(chapterId);
  } else {
    final previous = states[chapterId];
    states[chapterId] = (
      state: state,
      done: done ?? previous?.done ?? 0,
      total: total ?? previous?.total ?? 0,
      error: error == null ? null : downloadTranslateReasonGlitch(error),
    );
  }
  downloadTranslateStatesGlitch.value = states;
}

String downloadTranslateReasonGlitch(Object error) {
  final rejection = translationRejectionGlitch(error);
  if (rejection != null) return 'Apple Intelligence: $rejection';
  return switch (error) {
    AiApiRateLimitedGlitch(:final retryAfter) =>
      'rate limited${retryAfter == null ? '' : ' · ${retryAfter.inSeconds}s'}',
    HttpException(:final message) => message,
    _ => '$error'.split(RegExp(r'[(,\n]')).first.trim(),
  };
}

void cancelDownloadTranslateGlitch(int chapterId) {
  downloadTranslateJobsGlitch[chapterId]?.cancel();
  downloadTranslateOwnersGlitch[chapterId]?.cancel();
  downloadTranslateStateGlitch(chapterId, null);
}

final _baselineWrites = DbWriteQueue();

Future<File> _translateFileGlitch(String name) async => File(
  '${(await getApplicationSupportDirectory()).path}/glitch_translate/$name',
);

Future<void> excludeDownloadTranslationsGlitch(Set<int> chapterIds) async {
  if (chapterIds.isEmpty) return;
  final baseline = await _translateFileGlitch('downloads_baseline.json');
  await _baselineWrites.run(() async {
    if (!await baseline.exists()) return;
    await writeJsonFileGlitch(
      baseline,
      {
        ...(jsonDecode(await baseline.readAsString()) as List).cast<int>(),
        ...chapterIds,
      }.toList(),
    );
  });
}

Future<void> clearDownloadTranslationsGlitch() async {
  final baseline = await _translateFileGlitch('downloads_baseline.json');
  await _baselineWrites.run(() async {
    if (!await baseline.exists()) return;
    final downloaded = await downloadRepository.watchDownloaded().first;
    await writeJsonFileGlitch(
      baseline,
      {
        ...(jsonDecode(await baseline.readAsString()) as List).cast<int>(),
        ...downloaded.map((row) => row.id).whereType<int>(),
      }.toList(),
    );
  });
  await clearPageTranslateCacheGlitch();
  downloadTranslationMarkedGlitch.value++;
}

Future<Set<int>> downloadTranslationBaselineGlitch(
  File file,
  Set<int> completed,
) => _baselineWrites.run(() async {
  if (await file.exists()) {
    return (jsonDecode(await file.readAsString()) as List).cast<int>().toSet();
  }
  await writeJsonFileGlitch(file, completed.toList());
  return completed;
});

bool downloadTranslationForegroundGlitch(
  AppLifecycleState? state, {
  bool? ios,
  bool? android,
}) =>
    state == null ||
    state == AppLifecycleState.resumed ||
    ((ios ?? Platform.isIOS)
        ? state == AppLifecycleState.inactive
        : !(android ?? Platform.isAndroid));

Future<T> foregroundTranslationGlitch<T>(
  GlitchRequestCancellation cancellation,
  Future<T> Function(GlitchRequestCancellation) run, {
  bool? ios,
}) async {
  if (!(ios ?? Platform.isIOS)) return run(cancellation);
  for (;;) {
    final attempt = GlitchRequestCancellation();
    final back = Completer<void>();
    var held = false;
    void changed(AppLifecycleState? state) {
      if (!downloadTranslationForegroundGlitch(state, ios: true)) {
        held = true;
        attempt.cancel();
      } else if (held && !back.isCompleted) {
        back.complete();
      }
    }

    final unlisten = cancellation.listen(() {
      attempt.cancel();
      if (!back.isCompleted) back.complete();
    });
    final lifecycle = AppLifecycleListener(onStateChange: changed);
    changed(WidgetsBinding.instance.lifecycleState);
    try {
      return await run(attempt);
    } on GlitchRequestCancelled {
      cancellation.throwIfCancelled();
      if (!held) rethrow;
      await back.future;
      cancellation.throwIfCancelled();
    } finally {
      lifecycle.dispose();
      unlisten();
    }
  }
}

final downloadTranslateRunnerProviderGlitch =
    Provider<DownloadTranslateGlitch?>((ref) {
      final local = ref
          .watch(downloadTranslateSettingProviderGlitch)
          .asData
          ?.value;
      if (local == null) return null;
      if (!local) {
        final config = ref
            .watch(remoteUpscaleConfigProviderGlitch)
            .asData
            ?.value;
        if (config == null || config.url.trim().isEmpty) return null;
      }
      final runner = DownloadTranslateGlitch(ref, local: local)..start();
      ref.onDispose(runner.dispose);
      return runner;
    });

typedef _JobGlitch = ({
  int id,
  Chapter chapter,
  PageTranslateSettingGlitch setting,
  File marker,
  bool delegatedOnly,
  DownloadedChapter downloaded,
});

class DownloadTranslateGlitch {
  DownloadTranslateGlitch(
    this.ref, {
    NovelTranslationRuntimeGlitch? runtime,
    this.local = true,
    this.pauseFloor = const Duration(minutes: 5),
    this.debounce = const Duration(seconds: 3),
  }) : _runtime = runtime ?? NovelTranslationRuntimeGlitch();

  final Ref ref;
  final bool local;
  final _registered = <int>{};
  int _revision = 0;
  final Duration pauseFloor;
  final Duration debounce;
  DateTime? _pausedUntil;
  final _done = <int>{};
  final _assistantIds = <int>{};
  final _failedUntil = <int, DateTime>{};
  final NovelTranslationRuntimeGlitch _runtime;
  AppLifecycleListener? _lifecycle;
  Timer? _runtimeTimer;
  Future<bool>? _runtimeCheck;
  bool _foreground = true;
  bool _pendingDownloads = false, _handoff = false;
  StreamSubscription<List<Download>>? _pendingWatch;
  List<Download> _downloads = const [];
  bool _running = false, _dirty = false, _disposed = false;
  Set<int>? _initialIds;
  GlitchRequestCancellation? _cancellation;
  StreamSubscription<List<Download>>? _watch;
  Timer? _retry, _debounce;

  void start() {
    _foreground = downloadTranslationForegroundGlitch(
      WidgetsBinding.instance.lifecycleState,
      ios: _runtime.ios,
      android: _runtime.android,
    );
    _lifecycle = AppLifecycleListener(
      onStateChange: (state) {
        _foreground = downloadTranslationForegroundGlitch(
          state,
          ios: _runtime.ios,
          android: _runtime.android,
        );
        if (_foreground) {
          _runtime.resume();
          _wake();
        }
        if (_remaining > 0) unawaited(_checkRuntime());
      },
    );
    if (local) {
      _pendingWatch = downloadRepository.watchPendingStarted().listen((rows) {
        final pending = rows.any(
          (row) => row.chapter.value?.manga.value?.itemType == ItemType.manga,
        );
        if (pending == _pendingDownloads) return;
        if (_pendingDownloads && !pending) _handoff = true;
        _pendingDownloads = pending;
        unawaited(_checkRuntime());
        _wake();
      });
    }
    _watch = downloadRepository.watchDownloaded().listen((rows) {
      _initialIds ??= rows.map((row) => row.id).whereType<int>().toSet();
      _downloads = rows;
      _wake();
    });
    ref.listen(aiApiProviderGlitch, (_, _) => _reset());
    AiApiKeysGlitch.changed.addListener(_reset);
    assistantModelChangedGlitch.addListener(_modelChanged);
    ref.listen(pageTranslateProviderGlitch, (_, _) => _reset());
    ref.listen(remoteUpscaleConfigProviderGlitch, (_, _) => _reset());
    ref.listen(l10nLocaleStateProvider, (_, _) => _reset());
    titleReaderSettingsChangedGlitch.addListener(_reset);
    readingSessionGlitch.addListener(_session);
  }

  void dispose() {
    _disposed = true;
    AiApiKeysGlitch.changed.removeListener(_reset);
    assistantModelChangedGlitch.removeListener(_modelChanged);
    _clearRegistered();
    _cancellation?.cancel();
    _retry?.cancel();
    _debounce?.cancel();
    _runtimeTimer?.cancel();
    _lifecycle?.dispose();
    unawaited(_runtime.close());
    titleReaderSettingsChangedGlitch.removeListener(_reset);
    readingSessionGlitch.removeListener(_session);
    unawaited(_watch?.cancel());
    unawaited(_pendingWatch?.cancel());
  }

  void _session() {
    if (readingSessionActiveGlitch) {
      _cancellation?.cancel();
    } else {
      _wake();
    }
    unawaited(_checkRuntime());
  }

  void _clearRegistered() {
    _revision++;
    if (_registered.isEmpty) return;
    final states = {...downloadTranslateStatesGlitch.value};
    for (final id in _registered) {
      downloadTranslateJobsGlitch.remove(id);
      states.remove(id);
    }
    downloadTranslateStatesGlitch.value = states;
    _registered.clear();
  }

  void _modelChanged() {
    _done.removeAll(_assistantIds);
    _wake();
  }

  void reconnected() {
    resetAssistantContextHealthGlitch();
    _failedUntil.clear();
    _modelChanged();
  }

  void _reset() {
    _done.clear();
    _assistantIds.clear();
    _failedUntil.clear();
    _pausedUntil = null;
    _clearRegistered();
    _cancellation?.cancel();
    _wake();
  }

  void _wake() {
    if (_disposed) return;
    _dirty = true;
    _debounce ??= Timer(debounce, () {
      _debounce = null;
      if (!_running && !_disposed) unawaited(_drain());
    });
  }

  Future<bool> _checkRuntime() => _runtimeCheck ??= _refreshRuntime()
      .whenComplete(() => _runtimeCheck = null);

  int get _remaining =>
      !readingSessionActiveGlitch &&
          (_cancellation != null || _pendingDownloads || _handoff)
      ? 1
      : 0;

  Future<bool> _refreshRuntime() async {
    if (_disposed) return false;
    final remaining = _remaining;
    final foreground = _foreground;
    final allowed = await _runtime.check(
      remaining: remaining,
      foreground: foreground,
      wifiOnly:
          (Platform.isIOS || Platform.isAndroid) &&
          ((await settingsRepository.currentAsync)?.downloadOnlyOnWifi ??
              false),
    );
    if (_disposed) return false;
    if (remaining != _remaining || foreground != _foreground) {
      return _refreshRuntime();
    }
    if (!allowed) _cancellation?.cancel();
    _runtimeTimer?.cancel();
    if (_remaining > 0) {
      _runtimeTimer = Timer(const Duration(seconds: 1), () {
        unawaited(_checkRuntime());
      });
    }
    return allowed;
  }

  Future<PageTranslateSettingGlitch?> _setting(int? mangaId) async {
    final override = mangaId == null
        ? null
        : await ref.read(pageTranslateOverrideProviderGlitch(mangaId).future);
    return titlePageTranslateGlitch(
      override,
      await ref.read(pageTranslateProviderGlitch.future),
    );
  }

  void _register(int id, [GlitchRequestCancellation? cancellation]) {
    _registered.add(id);
    downloadTranslateJobsGlitch[id] = (
      cancel: () {
        _done.add(id);
        _assistantIds.remove(id);
        _registered.remove(id);
        cancellation?.cancel();
      },
      retry: () {
        _failedUntil.remove(id);
        _pausedUntil = null;
        _retry?.cancel();
        _wake();
      },
    );
  }

  Future<File> _marker(
    int chapterId,
    PageTranslateSettingGlitch setting,
    String assistant,
    String? lang,
  ) => downloadTranslationMarkerGlitch(
    chapterId,
    source: setting.resolvedSource(lang),
    target: setting.resolvedTarget(ref.read(l10nLocaleStateProvider)),
    ocr: setting.ocr,
    assistant: assistant,
    compatible: setting.compatible,
    consistencySummary: setting.effectiveConsistencySummary,
  );

  void _failed(int id, Object error) {
    downloadTranslateStateGlitch(
      id,
      DownloadTranslateStateGlitch.failed,
      error: error,
    );
    if (permanentTranslationFailureGlitch(error)) {
      downloadTranslateJobsGlitch.remove(id);
      _done.add(id);
      return;
    }
    _failedUntil[id] = DateTime.now().add(const Duration(minutes: 5));
    _retry?.cancel();
    _retry = Timer(const Duration(minutes: 5), _wake);
  }

  Future<void> _drain() async {
    _running = true;
    try {
      while (_dirty && !_disposed) {
        _dirty = false;
        if (_runtime.ios && !_foreground) return;
        if (_initialIds == null) return;
        if (_pausedUntil?.isAfter(DateTime.now()) ?? false) return;
        final revision = _revision;
        final baselineIds = !local
            ? const <int>{}
            : await downloadTranslationBaselineGlitch(
                await _translateFileGlitch('downloads_baseline.json'),
                _initialIds!,
              );
        if (!await PageTranslateOverrideGlitch.any()) {
          _done.addAll(_downloads.map((download) => download.id).nonNulls);
          continue;
        }
        final queue = <_JobGlitch>[];
        for (final download in List.of(_downloads)) {
          if (_disposed || readingSessionActiveGlitch) return;
          final id = download.id;
          if (id == null ||
              _done.contains(id) ||
              downloadTranslateOwnersGlitch.containsKey(id)) {
            continue;
          }
          if (_failedUntil[id]?.isAfter(DateTime.now()) == true) continue;
          if (downloadTranslateStatesGlitch.value[id]?.state ==
              DownloadTranslateStateGlitch.running) {
            continue;
          }
          final chapter = download.chapter.value;
          final manga = chapter?.manga.value;
          if (chapter == null ||
              manga == null ||
              manga.itemType != ItemType.manga) {
            _done.add(id);
            continue;
          }
          final delegatedOnly = !local || baselineIds.contains(id);
          try {
            if (delegatedOnly) {
              final owner = pageCacheOwnerGlitch(chapter);
              final config = await RemoteUpscaleConfigStoreGlitch.read();
              if (owner == null ||
                  config.url.trim().isEmpty ||
                  !await (await DelegatedImageGlitch.descriptorFile(
                    owner,
                    config,
                  )).exists()) {
                _done.add(id);
                continue;
              }
            }
            final setting = await _setting(manga.id);
            if (_disposed || revision != _revision) return;
            if (setting == null ||
                !setting.enabled ||
                setting.resolvedSource(manga.lang) ==
                    setting.resolvedTarget(ref.read(l10nLocaleStateProvider))) {
              _done.add(id);
              continue;
            }
            final supported = await setting.supportsNovelAndDownloads(
              ref.container,
            );
            if (_disposed || revision != _revision) return;
            if (!supported) {
              AppLogger.log(
                'Download translate: ${chapter.name}: skipped (translator default)',
              );
              _done.add(id);
              continue;
            }
            if (delegatedOnly) {
              if (!setting.useAssistant ||
                  !PageTranslateSettingGlitch.isAssistant(setting.ocr)) {
                continue;
              }
              final job = DelegatedImageGlitch(
                chapter,
                setting,
                setting.resolvedSource(manga.lang),
                setting.resolvedTarget(ref.read(l10nLocaleStateProvider)),
                '${manga.source}/${manga.name}',
                assistantChapterGlitch(chapter) ?? '',
                RemoteUpscaleConfigStoreGlitch.current,
                const {},
              );
              final saved = await job.read(includePages: false);
              if (saved == null ||
                  saved['descriptor']['generation'] != download.generation) {
                continue;
              }
            }
            if (setting.useAssistant) _assistantIds.add(id);
            final assistant = await downloadTranslationContextGlitch(setting);
            if (_disposed || revision != _revision) return;
            final marker = await _marker(id, setting, assistant, manga.lang);
            if (await marker.exists()) {
              if (_disposed || revision != _revision) return;
              if (_registered.remove(id)) {
                downloadTranslateStateGlitch(id, null);
              }
              _done.add(id);
              continue;
            }
            final downloaded = await findDownloadedChapter(chapter);
            if (downloaded == null) {
              _done.add(id);
              continue;
            }
            if (_disposed || revision != _revision) return;
            if (downloadTranslateOwnersGlitch.containsKey(id) ||
                _done.contains(id)) {
              continue;
            }
            queue.add((
              delegatedOnly: delegatedOnly,
              id: id,
              chapter: chapter,
              setting: setting,
              marker: marker,
              downloaded: downloaded,
            ));
            _register(id);
            downloadTranslateStateGlitch(
              id,
              DownloadTranslateStateGlitch.queued,
            );
          } catch (error) {
            if (_disposed || revision != _revision) return;
            if (downloadTranslateOwnersGlitch.containsKey(id) ||
                _done.contains(id)) {
              continue;
            }
            _register(id);
            _failed(id, error);
          }
        }
        for (final (
              :id,
              :chapter,
              :setting,
              :marker,
              :downloaded,
              :delegatedOnly,
            )
            in queue) {
          if (_disposed || readingSessionActiveGlitch) return;
          if (revision != _revision) return;
          if (_done.contains(id) ||
              !_registered.contains(id) ||
              downloadTranslateOwnersGlitch.containsKey(id)) {
            continue;
          }
          final cancellation = _cancellation = GlitchRequestCancellation();
          downloadTranslateOwnersGlitch[id] = cancellation;
          _register(id, cancellation);
          downloadTranslateStateGlitch(
            id,
            DownloadTranslateStateGlitch.running,
          );
          try {
            final owner = pageCacheOwnerGlitch(chapter);
            final cacheVersion = pageTranslationCacheGlitch.version(owner);
            await translateDownloadedChapterGlitch(
              chapter: chapter,
              downloaded: downloaded,
              setting: setting,
              locale: ref.read(l10nLocaleStateProvider),
              archivePages: zipPagesGlitch,
              translate: translatePageGlitch,
              cancellation: cancellation,
              allowed: _checkRuntime,
              delegatedOnly: delegatedOnly,
            );
            cancellation.throwIfCancelled();
            final context = await downloadTranslationContextGlitch(setting);
            cancellation.throwIfCancelled();
            if ((await _marker(
                  id,
                  setting,
                  context,
                  chapter.manga.value?.lang,
                )).path !=
                marker.path) {
              throw const GlitchRequestCancelled();
            }
            cancellation.throwIfCancelled();
            await markDownloadTranslationGlitch(marker, owner, cacheVersion);
            cancellation.throwIfCancelled();
            _registered.remove(id);
            downloadTranslateStateGlitch(id, null);
            _done.add(id);
            _failedUntil.remove(id);
          } on GlitchRequestCancelled {
            if (_disposed || revision != _revision) return;
            if (_done.contains(id)) continue;
            downloadTranslateStateGlitch(
              id,
              DownloadTranslateStateGlitch.queued,
            );
            if (!_disposed && !readingSessionActiveGlitch) {
              _retry?.cancel();
              _retry = Timer(const Duration(seconds: 10), _wake);
            }
            return;
          } on AiApiRateLimitedGlitch catch (error) {
            if (_disposed || revision != _revision || _done.contains(id)) {
              continue;
            }
            downloadTranslateStateGlitch(
              id,
              DownloadTranslateStateGlitch.paused,
              error: error,
            );
            final pause = Duration(
              seconds: (error.retryAfter ?? pauseFloor).inSeconds.clamp(
                pauseFloor.inSeconds,
                1800,
              ),
            );
            _pausedUntil = DateTime.now().add(pause);
            AppLogger.log(
              'Download translate: ${chapter.name}: rate limited, paused ${pause.inSeconds}s',
              logLevel: LogLevel.warning,
            );
            _retry?.cancel();
            _retry = Timer(pause, _wake);
            return;
          } catch (error) {
            if (!_disposed && revision == _revision && !_done.contains(id)) {
              _failed(id, error);
            }
          } finally {
            downloadTranslateOwnersGlitch.remove(id);
          }
        }
      }
    } catch (error) {
      AppLogger.log('Download translate: $error', logLevel: LogLevel.warning);
      if (!_disposed) {
        _retry?.cancel();
        _retry = Timer(const Duration(minutes: 5), _wake);
      }
    } finally {
      _cancellation = null;
      _handoff = false;
      _runtimeTimer?.cancel();
      await _runtimeCheck;
      if (!_disposed) await _checkRuntime();
      _running = false;
      if (_dirty && !_disposed) _wake();
    }
  }
}

Future<void> markDownloadTranslationGlitch(
  File marker,
  String? owner,
  int version,
) async {
  await pageTranslationCacheGlitch.write(marker, owner, version, () async {
    await marker.create(recursive: true);
  });
  downloadTranslationMarkedGlitch.value++;
}
