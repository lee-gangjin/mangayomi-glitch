import 'package:mangayomi/glitch/services/translate/download_translate_glitch.dart';

import 'dart:async';
import 'dart:io';

import 'package:mangayomi/glitch/services/translate/delegated_image_glitch.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/eval/model/m_bridge.dart';
import 'package:mangayomi/glitch/providers/novel_translation_queue_glitch.dart';
import 'package:mangayomi/glitch/services/isolate_service_glitch.dart';
import 'package:mangayomi/glitch/services/translate/page_translate_glitch.dart';
import 'package:mangayomi/glitch/services/upscale/remote_upscale_glitch.dart';
import 'package:mangayomi/glitch/services/upscale/upscale_glitch.dart';
import 'package:mangayomi/glitch/services/upscale/upscale_options_glitch.dart';
import 'package:mangayomi/glitch/services/wireguard/exit_route_glitch.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/modules/library/providers/file_scanner.dart';
import 'package:mangayomi/modules/manga/detail/providers/export_metadata.dart';
import 'package:mangayomi/modules/manga/download/providers/convert_to_cbz.dart';
import 'package:mangayomi/modules/more/settings/browse/providers/browse_state_provider.dart';
import 'package:mangayomi/modules/more/settings/downloads/providers/downloads_state_provider.dart';
import 'package:mangayomi/modules/more/settings/general/providers/general_state_provider.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/providers/storage_provider.dart';
import 'package:mangayomi/repositories/chapter_repository.dart';
import 'package:mangayomi/repositories/download_repository.dart';
import 'package:mangayomi/services/chapter_cache.dart';
import 'package:mangayomi/services/download_manager/download_gate.dart';
import 'package:mangayomi/services/get_chapter_pages.dart';
import 'package:mangayomi/services/get_video_list.dart';
import 'package:mangayomi/services/http/m_client.dart';
import 'package:mangayomi/services/http/rhttp/src/model/settings.dart';
import 'package:mangayomi/services/isolate_service.dart';
import 'package:mangayomi/utils/chapter_recognition.dart';
import 'package:mangayomi/utils/downloaded_page_file.dart';
import 'package:mangayomi/utils/extensions/string_extensions.dart';
import 'package:mangayomi/utils/headers.dart';
import 'package:mangayomi/utils/log/logger.dart';
import 'package:mangayomi/utils/reg_exp_matcher.dart';
import 'package:mangayomi/utils/utils.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'package:mangayomi/glitch/services/download_manager/video_download_glitch.dart';
import 'package:mangayomi/glitch/services/download_engine/android_service_glitch.dart';
import 'package:mangayomi/glitch/services/download_engine/assistant_transport_glitch.dart';
import 'package:mangayomi/glitch/services/download_engine/control_glitch.dart';
import 'package:mangayomi/glitch/services/download_engine/engine_glitch.dart';
import 'package:mangayomi/glitch/services/download_engine/ios_transport_glitch.dart';
import 'package:mangayomi/glitch/models/download_job_glitch.dart';
import 'package:mangayomi/glitch/services/download_engine/runner_glitch.dart';
import 'package:mangayomi/glitch/services/download_engine/transport_glitch.dart';

final _lifetime = Provider<void>((ref) {
  final owner = ref.container;
  ref.onDispose(() {
    if (identical(DownloadsGlitch._owner, owner)) DownloadsGlitch.dispose();
  });
});

Future<DownloadTranslateRequestGlitch?> downloadTranslateRequestGlitch(
  ProviderContainer container,
  Chapter chapter,
  Manga manga,
) async {
  DownloadTranslateRequestGlitch? skip(String why) {
    AppLogger.log('Download translate: ${chapter.name}: skipped ($why)');
    return null;
  }

  try {
    final setting = titlePageTranslateGlitch(
      await container.read(
        pageTranslateOverrideProviderGlitch(manga.id!).future,
      ),
      await container.read(pageTranslateProviderGlitch.future),
    );
    if (!setting.enabled ||
        !setting.useAssistant ||
        !PageTranslateSettingGlitch.isAssistant(setting.ocr)) {
      return skip(
        !setting.enabled
            ? 'overlay translation off'
            : !setting.useAssistant
            ? 'translator not the assistant'
            : 'text recognition not on the assistant',
      );
    }
    final source = setting.resolvedSource(manga.lang);
    final target = setting.resolvedTarget(
      container.read(l10nLocaleStateProvider),
    );
    if (source == target) return skip('source $source = target');
    return (
      delegated: await DelegatedImageGlitch.capture(
        chapter,
        setting,
        source,
        target,
        '${manga.source}/${manga.name}',
        assistantChapterGlitch(chapter) ?? '',
      ),
      source: source,
      target: target,
      ocr: setting.ocr,
      series: '${manga.source}/${manga.name}',
      chapter: assistantChapterGlitch(chapter) ?? '',
    );
  } catch (error) {
    return skip('$error');
  }
}

class DownloadsGlitch with WidgetsBindingObserver {
  DownloadsGlitch._(this._container);

  static DownloadsGlitch? _instance;
  static Future<DownloadsGlitch>? _starting;
  static ProviderContainer? _owner;
  static final ready = ValueNotifier<DownloadEngineGlitch?>(null);
  static final system = IosDownloadTransportGlitch();
  static final AssistantDownloadTransportGlitch assistant =
      AssistantDownloadTransportGlitch(
        fallbacks: () => transports,
        active: () => system.canStart,
      );
  static final transports = <DownloadTransportGlitch>[
    assistant,
    system,
    const DartDownloadTransportGlitch(),
  ];

  final ProviderContainer _container;
  late final DownloadEngineGlitch engine;
  var _network = (online: true, unmetered: true);
  var _scheduled = <int>{};
  Timer? _scan;
  StreamSubscription<List<ConnectivityResult>>? _connectivity;
  File? _pausedFile;

  static Future<DownloadsGlitch> of(ProviderContainer container) {
    final current = _owner;
    if (current != null && !identical(current, container)) {
      final previous = _starting;
      _starting = null;
      _instance = null;
      unawaited(previous?.then((downloads) => downloads._close()));
    }
    _owner = container;
    return _starting ??= DownloadsGlitch._(container)._start();
  }

  static void dispose() {
    final previous = _starting;
    _starting = null;
    _instance = null;
    _owner = null;
    unawaited(previous?.then((downloads) => downloads._close()));
  }

  static WidgetsBinding? _binding() {
    try {
      return WidgetsBinding.instance;
    } on FlutterError {
      return null;
    }
  }

  Future<void> _close() async {
    _binding()?.removeObserver(this);
    if (identical(ready.value, engine)) ready.value = null;
    system.detach(engine);
    assistant.detach(engine);
    await _connectivity?.cancel();
    _scan?.cancel();
    await engine.close();
  }

  static Future<void> start(WidgetRef ref) async {
    final downloads = await of(ProviderScope.containerOf(ref.context));
    downloads.engine
      ..release()
      ..wake();
  }

  static Future<void> request(
    ProviderContainer container,
    Chapter chapter, {
    bool? wifiOnly,
    VoidCallback? callback,
  }) async {
    final downloads = await of(container);
    final current = await downloadRepository.enqueue(chapter);
    if (current == null) {
      callback?.call();
      return;
    }
    DownloadServiceGlitch.instance.askPermission();
    downloads.engine.request(current.id!, wifiOnly: wifiOnly);
    await downloads.engine.settled(current.id!);
    callback?.call();
  }

  static Future<void> wake(ProviderContainer container) async =>
      (await of(container)).engine.wake();

  static bool get upstreamPool => false;

  static void pauseNow() => unawaited(pause());

  static void resumeNow(WidgetRef ref) =>
      unawaited(resume(ProviderScope.containerOf(ref.context)));

  static Future<void> pause() async {
    downloadsPaused.value = true;
    final downloads = _instance;
    if (downloads == null) return;
    downloads.engine.pause();
    unawaited(system.pauseAll());
    try {
      await downloads._pausedFile?.writeAsString('1', flush: true);
    } on FileSystemException {
      return;
    }
  }

  static Future<void> resume(ProviderContainer container) async {
    downloadsPaused.value = false;
    final downloads = await of(container);
    try {
      if (downloads._pausedFile?.existsSync() ?? false) {
        downloads._pausedFile!.deleteSync();
      }
    } on FileSystemException {
      unawaited(system.resumeAll());
      downloads.engine.resume();
      return;
    }
    unawaited(system.resumeAll());
    downloads.engine.resume();
  }

  Future<DownloadsGlitch> _start() async {
    try {
      final support = await getApplicationSupportDirectory();
      _pausedFile = File(p.join(support.path, 'glitch_downloads_paused'));
      await DownloadAssistantGlitch.load();
      await RemoteUpscaleConfigStoreGlitch.read();
    } catch (_) {
      _pausedFile = null;
    }
    final paused = _pausedFile?.existsSync() ?? false;
    downloadsPaused.value = paused;
    engine = DownloadEngineGlitch(
      runner: DownloadRunnerGlitch(_environment()).call,
      limits: () => (
        concurrent: _container.read(allowConcurrentDownloadsStateProvider)
            ? _container.read(concurrentDownloadsStateProvider)
            : 1,
        delaySeconds: _container.read(downloadDelaySecondsStateProvider),
        wifiOnly: _container.read(onlyOnWifiStateProvider),
      ),
      network: () => _network,
      foreground: () => _binding()?.lifecycleState != AppLifecycleState.paused,

      canStart: (planned) => planned || system.canStart,
      prepareAhead: () => system.supported ? 1 << 20 : 0,
      transferParallel: () => system.supported,
      prepareFirst: () => assistant.delegating,
      onPending: _pending,
      onFailed: (id, detail) {
        DownloadServiceGlitch.instance.failed(id);
        botToast('Download failed: $detail');
      },
      onCompleted: _completed,
      onFault: (id, error, stack) => AppLogger.log(
        'Download $id: $error\n$stack',
        logLevel: LogLevel.error,
      ),
    );
    try {
      final connectivity = Connectivity();
      _apply(await connectivity.checkConnectivity());
      if (!Platform.environment.containsKey('FLUTTER_TEST')) {
        _connectivity = connectivity.onConnectivityChanged.listen((results) {
          _apply(results);
          if (_network.online && identical(_owner, _container)) {
            _container
                .read(downloadTranslateRunnerProviderGlitch)
                ?.reconnected();
          }
          engine.wake();
        });
      }
    } catch (_) {
      _network = (online: true, unmetered: true);
    }
    if (!identical(_owner, _container)) return this;
    _binding()?.addObserver(this);
    _container.read(_lifetime);
    DownloadServiceGlitch.instance.attach(engine, onStop: pauseNow);
    DownloadControlGlitch.engine = engine;
    DownloadControlGlitch.onCancel = (id) => unawaited(system.cancelled(id));
    system.attach(
      engine,
      foreground: _binding()?.lifecycleState != AppLifecycleState.paused,
    );
    assistant.attach(engine);
    _instance = this;
    await engine.start(paused: paused);
    if (identical(_owner, _container)) ready.value = engine;
    return this;
  }

  void _apply(List<ConnectivityResult> results) {
    _network = (
      online: results.any((type) => type != ConnectivityResult.none),
      unmetered:
          results.contains(ConnectivityResult.wifi) ||
          results.contains(ConnectivityResult.ethernet),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    engine
      ..release()
      ..wake();
  }

  void _pending(Set<int> ids) {
    assistant.retainPending(ids);
    for (final id in _scheduled.difference(ids)) {
      unscheduleDownload(id);
    }
    for (final id in ids.difference(_scheduled)) {
      scheduleDownload(id);
    }
    _scheduled = ids;
  }

  void _completed(int id) {
    DownloadServiceGlitch.instance.completed(id);
    unawaited(system.completed(id));
    final chapter = chapterRepository.findByIdSync(id);
    chapter?.manga.loadSync();
    if (chapter?.manga.value?.itemType != ItemType.novel) return;
    unawaited(
      _container
          .read(novelTranslationQueueProviderGlitch.notifier)
          .prepareDownloaded()
          .catchError((Object _) {}),
    );
  }

  Map<String, String>? _sourceHeaders(Manga manga) =>
      (manga.isLocalArchive ?? false)
      ? null
      : _container.read(
          headersProvider(
            source: manga.source!,
            lang: manga.lang!,
            sourceId: manga.sourceId,
          ),
        );

  DownloadEnvironmentGlitch _environment() => DownloadEnvironmentGlitch(
    chapter: (id) {
      final chapter = chapterRepository.findByIdSync(id);
      if (chapter != null && !chapter.manga.isLoaded) chapter.manga.loadSync();
      return chapter;
    },
    folders: _folders,
    pages: (chapter, {required refresh}) async =>
        (await runBackgroundExtensionGlitch(
          () => _container.read(
            getChapterPagesProvider(
              chapter: chapter,
              forceRefresh: refresh,
            ).future,
          ),
        )).pageUrls,
    video: (chapter, {required refresh}) async {
      final provider = getVideoListProvider(episode: chapter);
      if (refresh) _container.invalidate(provider);
      final videos = await runBackgroundExtensionGlitch(
        () => _container.read(provider.future),
      );
      return selectDownloadVideoGlitch(videos.$1, MClient.init());
    },
    novel: (chapter) {
      final manga = chapter.manga.value!;
      final source = getSource(
        manga.lang!,
        manga.source!,
        manga.sourceId,
        installedOnly: true,
      );
      if (source == null) {
        throw const DownloadFatalGlitch('Novel source is unavailable');
      }
      return getIsolateService.get<String>(
        source: source,
        url: chapter.url!,
        query: manga.name ?? '',
        proxyServer: _container.read(androidProxyServerStateProvider),
        serviceType: 'getHtmlContent',
      );
    },
    headers: _sourceHeaders,
    cookies: MClient.getCookiesPref,
    userAgent: () => _container.read(userAgentStateProvider),
    client: () => MClient.httpClient(
      settings: const ClientSettings(
        throwOnStatusCode: false,
        tlsSettings: TlsSettings(verifyCertificates: false),
      ),
    ),
    transports: transports,
    archive: () => _container.read(saveAsCBZArchiveStateProvider),
    writeArchive: _archive,
    active: () => system.canStart,
    comicInfo: (chapter, pages) =>
        comicInfoXmlGlitch(_comicInfo(chapter), pages),
    upscaleMode: _upscaleMode,
    translate: _translate,
    finishImages: (chapter, folders, pages) async {
      await ChapterCache().putPageListToCache(chapter, pages);
      if (findMangaCoverFile(folders.series) != null) return;
      if (!folders.chapter.existsSync()) return;
      final images =
          folders.chapter
              .listSync()
              .whereType<File>()
              .where((file) => isRecognizedImageFile(file.path))
              .toList()
            ..sort((a, b) => a.path.compareTo(b.path));
      if (images.isEmpty) return;
      await exportMangaCoverFromFile(
        directory: folders.series,
        imageFile: images.first,
        onlyIfMissing: true,
        fromPage: true,
      );
    },
    finishSeries: (chapter, folders) async {
      final manga = chapter.manga.value!;
      unawaited(
        fetchMissingMangaCover(
          manga: manga,
          directory: folders.series,
          headers: _sourceHeaders(manga),
        ).catchError((Object _) {}),
      );
      _scan?.cancel();
      _scan = Timer(const Duration(seconds: 2), () {
        unawaited(
          _container
              .read(scanLocalLibraryProvider.future)
              .catchError((Object _) {}),
        );
      });
    },
  );

  Future<DownloadFoldersGlitch> _folders(Chapter chapter) async {
    final manga = chapter.manga.value!;
    final storage = StorageProvider();
    await storage.requestPermission();
    final series = await storage.getMangaMainDirectory(chapter);
    if (series == null) {
      throw const DownloadRetryGlitch('The download folder is unavailable');
    }
    await storage.createDirectorySafely(series.path);
    final headers = _sourceHeaders(manga);
    if (ExitRouteGlitch.of(headers) case final exit?) {
      await ExitRouteGlitch.port(exit);
    }
    await exportMangaMetadata(
      manga: manga,
      directory: series,
      headers: headers,
      onlyIfMissing: true,
      fetchCover: false,
    );
    final Directory folder;
    if (manga.itemType == ItemType.anime) {
      folder = Directory(
        p.join(series.path, chapter.name!.replaceForbiddenCharacters(' ')),
      );
    } else {
      final resolved = await storage.getMangaChapterDirectory(
        chapter,
        mangaMainDirectory: series,
      );
      if (resolved == null) {
        throw const DownloadRetryGlitch('The download folder is unavailable');
      }
      folder = resolved;
      await storage.createDirectorySafely(folder.path);
    }
    if (Platform.isAndroid) {
      final root = await storage.getDirectory();
      if (root != null) {
        final marker = File(p.join(root.path, '.nomedia'));
        if (!marker.existsSync()) await marker.create(recursive: true);
      }
    }
    return (series: series, chapter: folder);
  }

  Future<void> _archive(
    Chapter chapter,
    DownloadFoldersGlitch folders,
    int pages,
  ) async {
    await _container.read(
      convertToCBZProvider(
        folders.chapter.path,
        folders.series.path,
        chapter.name!.replaceForbiddenCharacters(' '),
        List.generate(
          pages,
          (index) => p.join(folders.chapter.path, padIndex(index)),
        ),
        comicInfo: _comicInfo(chapter),
      ).future,
    );
  }

  ComicInfoData _comicInfo(Chapter chapter) {
    final manga = chapter.manga.value!;
    return ComicInfoData(
      title: chapter.name,
      series: manga.name,
      number: ChapterRecognition()
          .parseChapterNumber(manga.name!, chapter.name!)
          .toString(),
      writer: manga.author,
      penciller: manga.artist,
      summary: manga.description,
      genre: manga.genre?.join(', '),
      translator: chapter.scanlator,
      publishingStatusStr: manga.status.name,
    );
  }

  Future<DownloadTranslateRequestGlitch?> _translate(
    Chapter chapter,
    Manga manga,
  ) => downloadTranslateRequestGlitch(_container, chapter, manga);

  Future<MangaUpscaleModeGlitch> _upscaleMode(Chapter chapter) async {
    final mode = await _container.read(downloadUpscaleProviderGlitch.future);
    if (mode != MangaUpscaleModeGlitch.remote) return mode;
    return resolveRemoteDownloadModeGlitch(
      await RemoteUpscaleConfigStoreGlitch.read(),
      await _container.read(mangaUpscaleProviderGlitch.future),
    );
  }
}
