import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart';
import 'package:mangayomi/glitch/eval/mihon/page_glitch.dart';
import 'package:mangayomi/glitch/models/download_plan_glitch.dart';
import 'package:mangayomi/glitch/services/http/cloudflare_headers_glitch.dart';
import 'package:mangayomi/glitch/services/http/request_pace_glitch.dart';
import 'package:mangayomi/glitch/services/http/subtitle_request_glitch.dart';
import 'package:mangayomi/utils/extension_request.dart';
import 'package:mangayomi/glitch/services/download_manager/archive_upscale_glitch.dart';
import 'package:mangayomi/glitch/services/download_manager/download_receipt_glitch.dart';
import 'package:mangayomi/glitch/services/download_manager/upscale_download_glitch.dart';
import 'package:mangayomi/glitch/services/download_manager/offline_subtitles_glitch.dart';
import 'package:mangayomi/glitch/services/download_manager/video_download_glitch.dart';
import 'package:mangayomi/glitch/services/upscale/remote_upscale_glitch.dart';
import 'package:mangayomi/glitch/services/upscale/upscale_glitch.dart';
import 'package:mangayomi/glitch/services/wireguard/exit_route_glitch.dart';
import 'package:mangayomi/services/http/hls_proxy.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/page.dart';
import 'package:mangayomi/models/video.dart';
import 'package:mangayomi/utils/extensions/string_extensions.dart';
import 'package:mangayomi/utils/reg_exp_matcher.dart';
import 'package:path/path.dart' as p;

import 'assistant_transport_glitch.dart';
import 'engine_glitch.dart';
import 'fetch_glitch.dart';
import 'hls_glitch.dart';

import 'package:mangayomi/glitch/models/download_job_glitch.dart';

import 'transport_glitch.dart';

typedef DownloadFoldersGlitch = ({Directory series, Directory chapter});

class DownloadEnvironmentGlitch {
  const DownloadEnvironmentGlitch({
    required this.chapter,
    required this.folders,
    required this.pages,
    required this.video,
    required this.novel,
    required this.headers,
    required this.cookies,
    required this.userAgent,
    required this.client,
    required this.transports,
    required this.archive,
    required this.writeArchive,
    this.remoteUpscale = RemoteUpscaleConfigStoreGlitch.read,
    this.archiveUpscale = queueArchiveUpscaleGlitch,
    this.pageUpscale = _upscalePages,
    this.translate = _noTranslate,
    required this.upscaleMode,
    required this.finishImages,
    required this.finishSeries,
    this.timeout = const Duration(seconds: 45),
  });

  final Chapter? Function(int id) chapter;
  final Future<DownloadFoldersGlitch> Function(Chapter) folders;
  final Future<List<PageUrl>> Function(Chapter, {required bool refresh}) pages;
  final Future<DownloadVideoGlitch?> Function(Chapter, {required bool refresh})
  video;
  final Future<String> Function(Chapter, DownloadRunGlitch) novel;
  final Map<String, String>? Function(Manga) headers;
  final Map<String, String> Function(String url) cookies;
  final String Function() userAgent;
  final Client Function() client;
  final List<DownloadTransportGlitch> transports;
  final bool Function() archive;
  final Future<void> Function(
    Chapter chapter,
    DownloadFoldersGlitch folders,
    int pages,
  )
  writeArchive;
  final Future<RemoteUpscaleConfigGlitch> Function() remoteUpscale;
  final Future<void> Function({
    required int id,
    required File archive,
    required RemoteUpscaleConfigGlitch config,
    required int mode,
    required bool Function() cancelled,
    required Future<void> Function(int, int) onProgress,
  })
  archiveUpscale;
  final Future<void> Function(
    Directory directory,
    int count,
    int mode, {
    required bool Function() cancelled,
    required Future<void> Function(int) onPage,
    Future<void> Function(int)? arrived,
  })
  pageUpscale;
  final Future<DownloadTranslateRequestGlitch?> Function(Chapter, Manga)
  translate;
  final Future<MangaUpscaleModeGlitch> Function(Chapter) upscaleMode;
  final Future<void> Function(
    Chapter chapter,
    DownloadFoldersGlitch folders,
    List<PageUrl> pages,
  )
  finishImages;
  final Future<void> Function(Chapter chapter, DownloadFoldersGlitch folders)
  finishSeries;
  final Duration timeout;

  static Future<DownloadTranslateRequestGlitch?> _noTranslate(
    Chapter chapter,
    Manga manga,
  ) async => null;

  static Future<void> _upscalePages(
    Directory directory,
    int count,
    int mode, {
    required bool Function() cancelled,
    required Future<void> Function(int) onPage,
    Future<void> Function(int)? arrived,
  }) =>
      DownloadUpscalerGlitch(cancelled: cancelled)
          .process(directory, count, mode, onPage: onPage, arrived: arrived);
}

class DownloadRunnerGlitch {
  const DownloadRunnerGlitch(this.env);
  final DownloadEnvironmentGlitch env;

  Future<void> call(DownloadRunGlitch run) async {
    final chapter = env.chapter(run.job.id);
    final manga = chapter?.manga.value;
    if (chapter == null || manga == null || chapter.name == null) {
      throw const DownloadFatalGlitch('The chapter no longer exists');
    }
    final folders = await env.folders(chapter);
    run.check();
    switch (manga.itemType) {
      case ItemType.manga:
        await _images(run, chapter, manga, folders);
      case ItemType.anime:
        await _video(run, chapter, manga, folders);
      case ItemType.novel:
        await _novel(run, chapter, folders);
    }
    run.check();
    await env.finishSeries(chapter, folders);
  }

  String _name(Chapter chapter) =>
      chapter.name!.replaceForbiddenCharacters(' ');

  String _identity(Chapter chapter, Manga manga) =>
      '${manga.sourceId}|${manga.source}|${manga.lang}|${chapter.url}|'
      '${manga.itemType.name}';

  Map<String, String> _headers(Manga manga, PageUrl page) {
    final request = Request('GET', Uri.parse(page.url))
      ..headers.addAll(imageHeadersGlitch(env.headers(manga), page.headers));
    applyStoredRequestHeadersGlitch(
      request,
      cookieHeaders: env.cookies(page.url),
      userAgent: env.userAgent(),
    );
    request.headers.putIfAbsent(
      HttpHeaders.userAgentHeader,
      () => userAgentGlitch(env.userAgent()),
    );
    return Map.of(request.headers);
  }

  DownloadFetchGlitch _fetch(DownloadRunGlitch run, [SourcePaceGlitch? pace]) =>
      DownloadFetchGlitch(
        pace: pace,
        env.client(),
        onCancel: run.onCancel,
        cancelled: () => run.cancelled,
      );

  Future<DownloadPlan> _plan(
    DownloadRunGlitch run,
    Chapter chapter,
    Manga manga,
    Future<DownloadPlan?> Function(bool refresh) prepare,
  ) async {
    final identity = _identity(chapter, manga);
    final stored = DownloadPlan.decode(
      run.row?.transferPlan,
      identity: identity,
    );
    if (stored != null) return stored;
    await run.stage(DownloadStageGlitch.preparing);
    final DownloadPlan? plan;
    try {
      plan = await prepare(run.job.attempts > 0).timeout(env.timeout);
    } on DownloadFaultGlitch {
      rethrow;
    } catch (error) {
      run.check();
      throw DownloadRetryGlitch('Failed to prepare download: $error');
    }
    run.check();
    if (plan == null) {
      throw const DownloadRetryGlitch(
        'No downloadable content returned by source',
      );
    }
    final own = plan.pages.any(
      (page) => ExitRouteGlitch.loopback(Uri.tryParse(page.url)?.host ?? ''),
    );
    final remoteSubtitles = plan.video?.subtitles?.any(
      (s) =>
          s.headers != null || (s.file?.trimLeft().startsWith('http') ?? false),
    );
    if (!own && remoteSubtitles != true) {
      await run.plan(plan.encode());
    }
    return plan;
  }

  Future<void> _transfer(
    DownloadRunGlitch run,
    DownloadTransferGlitch transfer,
    void Function(double) progress, [
    SourcePaceGlitch? pace,
  ]) async {
    await run.stage(DownloadStageGlitch.transferring);
    final transport = env.transports.firstWhere(
      (candidate) => candidate.accepts(transfer),
      orElse: () => throw const DownloadFatalGlitch('No transport available'),
    );
    await transport.transfer(transfer, _fetch(run, pace), progress);
    run.check();
  }

  Future<void> _images(
    DownloadRunGlitch run,
    Chapter chapter,
    Manga manga,
    DownloadFoldersGlitch folders,
  ) async {
    final identity = _identity(chapter, manga);
    final plan = await _plan(run, chapter, manga, (refresh) async {
      final pages = await env.pages(chapter, refresh: refresh);
      if (pages.isEmpty || pages.any((page) => page.url.trim().isEmpty)) {
        return null;
      }
      final files = <PageUrl>[];
      for (final item in pages) {
        run.check();
        var page = item;
        if (item is MihonPageGlitch) {
          final (url, headers) = await item.resolve();
          page = PageUrl('$url', headers: headers ?? item.headers);
        }
        files.add(PageUrl(page.url.trim(), headers: _headers(manga, page)));
      }
      return DownloadPlan(
        identity: identity,
        kind: 'images',
        pages: files,
        createdAt: DateTime.now().millisecondsSinceEpoch,
      );
    });
    final name = _name(chapter);
    final archive = File(p.join(folders.series.path, '$name.cbz'));
    final archived =
        env.archive() &&
        (archive.existsSync() ||
            File(p.join(folders.series.path, '${chapter.name}.cbz'))
                .existsSync());
    final mode = await env.upscaleMode(chapter);
    final upscale = mode != MangaUpscaleModeGlitch.off;
    final config = upscale ? await env.remoteUpscale() : null;
    final batch = upscale && !mode.localOnly && config!.active;
    final share = upscale && (batch || !archived) ? 0.5 : 1.0;
    final count = plan.pages.length;
    var received = archived ? 1.0 : 0.0;
    var done = 0;
    void report() =>
        run.progress(share * received + (1 - share) * done / count);
    var arrival = Completer<bool>();
    void signal(bool more) {
      if (arrival.isCompleted) return;
      arrival.complete(more);
      if (more) arrival = Completer<bool>();
    }

    final files = [
      for (var index = 0; index < count; index++)
        PageUrl(
          plan.pages[index].url,
          headers: plan.pages[index].headers,
          fileName: p.join(folders.chapter.path, padIndex(index)),
        ),
    ];
    var failed = false;
    Future<void>? upscaling;
    if (!archived) {
      if (upscale && !batch) {
        upscaling = env.pageUpscale(
          folders.chapter,
          count,
          mode.nativeMode,
          cancelled: () => failed || run.cancelled,
          onPage: (pages) async {
            done = pages;
            report();
          },
          arrived: (index) async {
            while (true) {
              final more = arrival.future;
              if (verifiedDownloadImageGlitch(files[index]) != null ||
                  !await more) {
                return;
              }
            }
          },
        )..ignore();
      }
      try {
        await _transfer(
          run,
          DownloadTransferGlitch(
            kind: 'images',
            identity: identity,
            id: chapter.id!,
            generation: run.job.generation,
            title: chapter.name!,
            translate: await env.translate(chapter, manga),
            files: files,
          ),
          (fraction) {
            received = fraction;
            report();
            signal(true);
          },
          SourcePaceGlitch.of(env.headers(manga)),
        );
      } catch (_) {
        failed = true;
        signal(false);
        await upscaling?.catchError((_) {});
        rethrow;
      }
      signal(false);
    }
    await run.stage(DownloadStageGlitch.finalizing);
    received = 1;
    report();
    if (batch) {
      if (!archived) await env.writeArchive(chapter, folders, count);
      if (!archive.existsSync()) {
        throw const DownloadRetryGlitch('The original archive was not saved');
      }
      run.check();
      await env.archiveUpscale(
        id: chapter.id!,
        archive: archive,
        config: config,
        mode: mode.nativeMode,
        cancelled: () => run.cancelled,
        onProgress: (done, total) async => run.progress(
          total == 0 ? share : share + (1 - share) * done / total,
        ),
      );
      run.check();
      await env.finishImages(chapter, folders, plan.pages);
      return;
    }
    if (archived) return;
    if (upscaling != null) {
      await upscaling;
      run.check();
    }
    await env.finishImages(chapter, folders, plan.pages);
    if (env.archive() && !archive.existsSync()) {
      await env.writeArchive(chapter, folders, count);
    }
  }

  Future<void> _video(
    DownloadRunGlitch run,
    Chapter chapter,
    Manga manga,
    DownloadFoldersGlitch folders,
  ) async {
    final identity = _identity(chapter, manga);
    final plan = await _plan(run, chapter, manga, (refresh) async {
      final selected = await env.video(chapter, refresh: refresh);
      if (selected == null) return null;
      final page = PageUrl(
        selected.video.url.trim(),
        headers: selected.video.headers,
      );
      return DownloadPlan(
        identity: identity,
        kind: selected.hls ? 'hls' : 'video',
        pages: [PageUrl(page.url, headers: _headers(manga, page))],
        video: selected.video,
        createdAt: DateTime.now().millisecondsSinceEpoch,
      );
    });
    final name = _name(chapter);
    final source = plan.pages.single;
    final output = p.join(folders.series.path, '$name.mp4');
    final transfer = DownloadTransferGlitch(
      kind: plan.kind,
      id: chapter.id!,
      generation: run.job.generation,
      title: chapter.name!,
      identity: identity,
      subtitles: plan.video?.subtitles ?? const [],
      files: [PageUrl(source.url, headers: source.headers, fileName: output)],
      temp: Directory(
        p.join(
          folders.series.path,
          hlsTempNameGlitch(
            '${chapter.id}:${source.url.split('?').first.replaceFirst(RegExp(r'^http://127\.0\.0\.1:\d+/'), '/')}',
          ),
        ),
      ),
    );
    final proxy = HlsProxyService.instance;
    proxy.claimPlaybackGlitch([source.url], run, inputsOnly: true);
    try {
      await _transfer(run, transfer, run.progress);
    } finally {
      proxy.stopPrefetchGlitch(run);
    }
    await run.stage(DownloadStageGlitch.finalizing);
    run.progress(1);
    await _subtitles(
      run,
      plan.video?.subtitles ?? const [],
      source.headers,
      Directory('${p.join(folders.series.path, name)}_subtitles'),
    );
  }

  Future<void> _subtitles(
    DownloadRunGlitch run,
    List<Track> tracks,
    Map<String, String>? headers,
    Directory directory,
  ) async {
    final fetch = _fetch(run);
    final assistant = env.transports
        .whereType<AssistantDownloadTransportGlitch>()
        .firstOrNull;
    Future<List<int>> load(Track track, String content) async {
      if (!content.startsWith('http')) return utf8.encode(content);
      if (track.headers == null) {
        return await assistant?.subtitle(run.job.id, content) ??
            await fetch.bytes(content, headers);
      }
      final scoped = ExitRouteGlitch.stamp(
        ExitRouteGlitch.strip(track.headers),
        ExitRouteGlitch.of(headers),
      );
      final cancellation = GlitchRequestCancellation();
      final detach = run.onCancel(cancellation.cancel);
      try {
        return utf8.encode(
          await readSubtitleGlitch(content, scoped, cancellation),
        );
      } finally {
        detach();
      }
    }

    try {
      await saveOfflineSubtitlesGlitch(directory, tracks, load, run.check);
    } finally {
      await assistant?.release(run.job.id);
    }
  }

  Future<void> _novel(
    DownloadRunGlitch run,
    Chapter chapter,
    DownloadFoldersGlitch folders,
  ) async {
    await run.stage(DownloadStageGlitch.transferring);
    final String html;
    try {
      html = await env.novel(chapter, run).timeout(env.timeout);
    } on DownloadFaultGlitch {
      rethrow;
    } catch (error) {
      run.check();
      throw DownloadRetryGlitch('Failed to read the chapter: $error');
    }
    run.check();
    if (html.trim().isEmpty) {
      throw const DownloadRetryGlitch(
        'The source returned empty novel content',
      );
    }
    await run.stage(DownloadStageGlitch.finalizing);
    final file = File(p.join(folders.chapter.path, '${_name(chapter)}.html'));
    await file.parent.create(recursive: true);
    final staged = File('${file.path}.glitch-part');
    await staged.writeAsString(html, flush: true);
    await staged.rename(file.path);
    run.progress(1);
  }
}
