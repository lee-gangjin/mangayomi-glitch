import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'package:http/testing.dart';
import 'package:mangayomi/glitch/services/download_engine/assistant_transport_glitch.dart';
import 'package:mangayomi/glitch/services/download_engine/engine_glitch.dart';
import 'package:mangayomi/glitch/models/download_job_glitch.dart';
import 'package:mangayomi/glitch/services/download_engine/runner_glitch.dart';
import 'package:mangayomi/glitch/services/download_engine/transport_glitch.dart';
import 'package:mangayomi/glitch/services/upscale/remote_upscale_glitch.dart';
import 'package:mangayomi/glitch/services/upscale/upscale_glitch.dart';
import 'package:mangayomi/glitch/services/http/media_request_glitch.dart';
import 'package:mangayomi/services/http/hls_proxy.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/page.dart';
import 'package:mangayomi/models/video.dart';
import 'package:mangayomi/repositories/download_repository.dart';

import '../../repositories/download_queue_database_glitch.dart';
import 'wait_glitch.dart';

final class _SubtitleServer extends IOOverrides {
  _SubtitleServer(this.port);
  final int port;
  @override
  Future<ConnectionTask<Socket>> socketStartConnect(
    dynamic host,
    int port, {
    dynamic sourceAddress,
    int sourcePort = 0,
  }) {
    if (host is InternetAddress && host.address == '8.8.8.8') {
      return super.socketStartConnect(InternetAddress.loopbackIPv4, this.port);
    }
    return super.socketStartConnect(
      host,
      port,
      sourceAddress: sourceAddress,
      sourcePort: sourcePort,
    );
  }
}

void main() {
  final database = DownloadQueueDatabaseGlitch();
  late HttpServer server;
  late Directory root;
  late http.Client client;
  late DateTime clock;
  late List<String> events;
  late Map<String, int> hits;
  late Set<String> refused;
  late List<bool> refreshes;
  late List<bool> fresh;
  String? playlist;
  String? media;
  Track? subtitle;
  var token = 1;
  var archive = false;
  var mode = MangaUpscaleModeGlitch.off;
  var remote = const RemoteUpscaleConfigGlitch();
  var prepareFailures = 0;
  Completer<String>? novelHold;
  Completer<void>? gate;
  DownloadEngineGlitch? engine;
  final png = Uint8List.fromList([
    0x89,
    0x50,
    0x4e,
    0x47,
    0x0d,
    0x0a,
    0x1a,
    0x0a,
    ...List.filled(64, 7),
  ]);

  String base() => 'http://127.0.0.1:${server.port}';

  Future<void> add(int id, ItemType type) async {
    final isar = database.isar;
    isar.writeTxnSync(() {
      isar.mangas.putSync(
        Manga(
          id: id,
          source: 'source',
          author: '',
          artist: '',
          genre: const [],
          imageUrl: '',
          lang: 'en',
          link: '',
          name: 'Series',
          status: Status.ongoing,
          description: '',
          sourceId: id,
          itemType: type,
        ),
      );
      final chapter = Chapter(id: id, mangaId: id, name: 'Chapter $id')
        ..url = '/c/$id';
      isar.chapters.putSync(chapter);
      chapter.manga.value = isar.mangas.getSync(id);
      chapter.manga.saveSync();
    });
    await downloadRepository.enqueue(isar.chapters.getSync(id)!);
  }

  DownloadEngineGlitch build([DownloadTransportGlitch? transport]) {
    final env = DownloadEnvironmentGlitch(
      chapter: (id) {
        final chapter = database.isar.chapters.getSync(id);
        chapter?.manga.loadSync();
        return chapter;
      },
      folders: (chapter) async => (
        series: Directory('${root.path}/Series')..createSync(recursive: true),
        chapter: Directory('${root.path}/Series/${chapter.name}')
          ..createSync(recursive: true),
      ),
      pages: (chapter, {required refresh}) async {
        refreshes.add(refresh);
        if (prepareFailures > 0) {
          prepareFailures--;
          throw StateError('source down');
        }
        return [for (var i = 0; i < 3; i++) PageUrl('${base()}/p$i?t=$token')];
      },
      video: (chapter, {required refresh}) async => (
        video: Video(
          playlist ?? media ?? '${base()}/video',
          'q',
          '${base()}/video',
          subtitles: [
            subtitle ?? Track(file: '${base()}/sub', label: 'English'),
          ],
        ),
        hls: playlist != null,
      ),
      novel: (chapter, run) => novelHold?.future ?? Future.value('<p>text</p>'),
      headers: (manga) => {
        'User-agent': 'UA',
        'Referer': transport == null ? 'r' : 'r/${manga.sourceId}',
      },
      cookies: (_) => const {},
      userAgent: () => 'App browser',
      client: () => client,
      transports: [?transport, const DartDownloadTransportGlitch(workers: 2)],
      archive: () => archive,
      writeArchive: (chapter, folders, pages) async {
        events.add('archive $pages');
        File('${folders.series.path}/${chapter.name}.cbz')
            .writeAsStringSync('z');
      },
      upscaleMode: (_) async => mode,
      remoteUpscale: () async => remote,
      archiveUpscale:
          ({
            required id,
            required archive,
            required config,
            required mode,
            required cancelled,
            required onProgress,
          }) async {
            events.add('upscale archive ${archive.existsSync()}');
            await onProgress(1, 2);
          },
      pageUpscale:
          (
            directory,
            count,
            mode, {
            required cancelled,
            required onPage,
            arrived,
          }) async {
            for (var i = 0; i < count; i++) {
              await arrived!(i);
              fresh.add(hits.containsKey('/p$i?t=$token'));
            }
            if (cancelled()) throw StateError('stopped');
            events.add('upscale pages $count');
            await onPage(count);
          },
      finishImages: (chapter, folders, pages) async =>
          events.add('images ${pages.length}'),
      finishSeries: (chapter, folders) async => events.add('series'),
      timeout: const Duration(milliseconds: 300),
    );
    return engine = DownloadEngineGlitch(
      runner: DownloadRunnerGlitch(env).call,
      limits: () => (concurrent: 2, delaySeconds: 0, wifiOnly: false),
      network: () => (online: true, unmetered: true),
      now: () => clock,
    );
  }

  DownloadStageGlitch stage(int id) =>
      DownloadStageGlitch.of(downloadRepository.getById(id)!);

  setUp(() async {
    HttpOverrides.global = null;
    root = await Directory.systemTemp.createTemp('runner-glitch-');
    client = IOClient(HttpClient());
    clock = DateTime(2026, 11, 25, 12);
    events = [];
    hits = {};
    refused = {};
    refreshes = [];
    fresh = [];
    token = 1;
    archive = false;
    mode = MangaUpscaleModeGlitch.off;
    remote = const RemoteUpscaleConfigGlitch();
    prepareFailures = 0;
    novelHold = null;
    playlist = null;
    media = null;
    subtitle = null;
    gate = null;
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      final target = request.uri.toString();
      hits[target] = (hits[target] ?? 0) + 1;
      if (target == '/scoped.ass') {
        expect(request.headers.value('referer'), 'subtitle-only');
        expect(request.headers.value('cookie'), 'subtitle-cookie');
        expect(request.headers.value('x-glitch-exit'), isNull);
        request.response.write('[Script Info]\nTitle: Offline');
        return request.response.close();
      }
      expect(request.headers.value('user-agent'), 'UA');
      if (refused.contains(target)) {
        request.response.statusCode = 403;
      } else if (request.uri.path == '/video') {
        await gate?.future;
        request.response.add(List.filled(3000, 5));
      } else if (request.uri.path == '/sub') {
        request.response.write('1\n00:00 --> 00:01\nhi\n');
      } else {
        expect(request.headers.value('referer'), 'r');
        await gate?.future;
        request.response.add(png);
      }
      await request.response.close();
    });
  });

  tearDown(() async {
    await engine?.close();
    engine = null;
    client.close();
    await server.close(force: true);
    await root.delete(recursive: true);
  });

  test(
    'a manga chapter is prepared, transferred, finished and archived',
    () async {
      archive = true;
      await add(1, ItemType.manga);
      final running = build();
      await running.start();
      await running.idle();
      final row = downloadRepository.getById(1)!;
      expect(stage(1), DownloadStageGlitch.complete);
      expect(row.succeeded, 100);
      expect(row.transferPlan, null);
      expect(events, ['images 3', 'archive 3', 'series']);
      expect(
        Directory('${root.path}/Series/Chapter 1')
            .listSync()
            .where((e) => e.path.endsWith('.png'))
            .length,
        3,
      );
    },
  );

  test(
    'image jobs with identical page URLs retain distinct stable keys',
    () async {
      final api = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => api.close(force: true));
      final keys = <String, List<String>>{};
      api.listen((request) async {
        final response = request.response;
        response.headers.contentType = ContentType.json;
        if (request.uri.path == '/v1/health') {
          response.write('{"download_jobs":{"kinds":["images"]}}');
        } else if (request.method == 'PUT') {
          final body =
              jsonDecode(await utf8.decoder.bind(request).join()) as Map;
          keys
              .putIfAbsent(body['title'] as String, () => [])
              .add(request.uri.pathSegments.last);
          response.write('{"state":"queued"}');
        } else {
          response.statusCode = 404;
          response.write('{}');
        }
        await response.close();
      });
      final assistant = AssistantDownloadTransportGlitch(
        fallbacks: () => const [],
        enabled: () => true,
        loopback: (_) => false,
        config: () =>
            RemoteUpscaleConfigGlitch(url: 'http://127.0.0.1:${api.port}'),
        network: () => null,
      );
      addTearDown(assistant.detach);
      await add(1, ItemType.manga);
      await add(2, ItemType.manga);
      final second = database.isar.chapters.getSync(2)!..url = '/c/1';
      database.isar.writeTxnSync(() => database.isar.chapters.putSync(second));
      final running = build(assistant);
      await running.start();
      await running.idle();
      await running.returned(1, running.store.row(1)!.generation);
      await running.idle();
      expect(keys['Chapter 1'], hasLength(2));
      expect(keys['Chapter 1']!.toSet(), hasLength(1));
      expect(keys['Chapter 2']!.single, isNot(keys['Chapter 1']!.first));
    },
  );

  test('a failed preparation is retried with a forced refresh', () async {
    prepareFailures = 1;
    await add(1, ItemType.manga);
    final running = build();
    await running.start();
    await running.idle();
    expect(stage(1), DownloadStageGlitch.waiting);
    expect(downloadRepository.getById(1)!.detail, startsWith('retry'));
    clock = clock.add(const Duration(minutes: 1));
    running.wake();
    await running.idle();
    expect(stage(1), DownloadStageGlitch.complete);
    expect(refreshes, [false, true]);
  });

  test(
    'refused pages are prepared again and received pages are kept',
    () async {
      await add(1, ItemType.manga);
      final running = build();
      await running.start();
      await running.idle();
      expect(stage(1), DownloadStageGlitch.complete);
      await add(2, ItemType.manga);
      hits.clear();
      refused.add('/p2?t=1');
      final again = running;
      again.wake();
      await again.idle();
      expect(stage(2), DownloadStageGlitch.waiting);
      expect(downloadRepository.getById(2)!.transferPlan, null);
      token = 2;
      clock = clock.add(const Duration(minutes: 1));
      again.wake();
      await again.idle();
      expect(stage(2), DownloadStageGlitch.complete);
      expect(hits['/p0?t=1'], 1);
      expect(hits['/p2?t=2'], 1);
      expect(hits.containsKey('/p0?t=2'), true);
    },
  );

  test(
    'a scoped subtitle is saved offline with only its own headers',
    () async {
      final previous = IOOverrides.current;
      IOOverrides.global = _SubtitleServer(server.port);
      addTearDown(() => IOOverrides.global = previous);
      subtitle = Track(
        file: 'http://8.8.8.8/scoped.ass',
        label: 'English',
        headers: {'Referer': 'subtitle-only', 'Cookie': 'subtitle-cookie'},
      );
      await add(1, ItemType.anime);
      final running = build();
      await running.start();
      await running.idle();
      expect(stage(1), DownloadStageGlitch.complete);
      final file = File('${root.path}/Series/Chapter 1_subtitles/English.ass');
      expect(file.readAsStringSync(), '[Script Info]\nTitle: Offline');
      expect(hits['/scoped.ass'], 1);
    },
  );

  test(
    'a signed external subtitle is not stored in a resumable plan',
    () async {
      media = 'https://video.example/video.mp4';
      subtitle = Track(
        file: 'https://subs.example/track?sig=secret',
        label: 'English',
      );
      client.close();
      final started = Completer<void>();
      gate = Completer();
      client = MockClient((request) async {
        if (request.url.host == 'video.example') {
          started.complete();
          await gate!.future;
          return http.Response.bytes(List.filled(3000, 5), 200);
        }
        return http.Response('WEBVTT\n\n00:00 --> 00:01\nhi', 200);
      });
      await add(1, ItemType.anime);
      final running = build();
      await running.start();
      await started.future;
      final plan = downloadRepository.getById(1)!.transferPlan;
      gate!.complete();
      await running.idle();
      expect(plan, isNull);
      expect(stage(1), DownloadStageGlitch.complete);
      final dir = Directory('${root.path}/Series/Chapter 1_subtitles');
      expect(File('${dir.path}/English.vtt').existsSync(), isTrue);
      expect(
        File('${dir.path}/.order-glitch.json').readAsStringSync(),
        '["English.vtt"]',
      );
    },
  );

  test('an episode is saved with its subtitles before it completes', () async {
    await add(1, ItemType.anime);
    final running = build();
    await running.start();
    await running.idle();
    expect(stage(1), DownloadStageGlitch.complete);
    expect(File('${root.path}/Series/Chapter 1.mp4').lengthSync(), 3000);
    expect(
      File('${root.path}/Series/Chapter 1_subtitles/English.srt').existsSync(),
      true,
    );
    expect(events, ['series']);
  });

  test(
    'a batch upscale saves the original archive before it is sent',
    () async {
      mode = MangaUpscaleModeGlitch.realcugan;
      remote = const RemoteUpscaleConfigGlitch(enabled: true, url: 'http://a');
      await add(1, ItemType.manga);
      final running = build();
      await running.start();
      await running.idle();
      expect(stage(1), DownloadStageGlitch.complete);
      expect(events, [
        'archive 3',
        'upscale archive true',
        'images 3',
        'series',
      ]);
    },
  );

  test('a local upscale runs on the pages before they are archived', () async {
    mode = MangaUpscaleModeGlitch.realcugan;
    archive = true;
    await add(1, ItemType.manga);
    final running = build();
    await running.start();
    await running.idle();
    expect(stage(1), DownloadStageGlitch.complete);
    expect(events, ['upscale pages 3', 'images 3', 'archive 3', 'series']);
  });

  Future<DownloadEngineGlitch> receiving() async {
    mode = MangaUpscaleModeGlitch.realcugan;
    await add(1, ItemType.manga);
    gate = Completer();
    final running = build();
    await running.start();
    await untilGlitch(() => hits.isNotEmpty);
    return running;
  }

  test(
    'stopping playback keeps the shared playlist until the download ends',
    () async {
      final proxy = HlsProxyService.instance;
      const entry = 'http://cdn.example/playlist.m3u8';
      final url = playlist = await proxy.createPlaylistUrlGlitch(
        entry,
        [
          {
            'url': entry,
            'body': '#EXTM3U\n#EXTINF:2,\nvideo\n#EXT-X-ENDLIST\n',
          },
        ],
        {
          'http://cdn.example': {'User-Agent': 'UA'},
        },
        client: MediaRequestGlitch(
          lookup: (_) async => [InternetAddress('8.8.8.8')],
          connect: (_, _) =>
              Socket.startConnect(InternetAddress.loopbackIPv4, server.port),
        ),
      );
      await add(1, ItemType.anime);
      gate = Completer();
      final running = build();
      await running.start();
      await untilGlitch(() => hits.containsKey('/video'));
      final player = Object();
      proxy.claimPlaybackGlitch([url], player);
      proxy.stopPrefetchGlitch(player);
      final status = (await client.get(Uri.parse(url))).statusCode;
      gate!.complete();
      await running.idle();
      expect(status, 200);
      expect(stage(1), DownloadStageGlitch.complete);
      expect((await client.get(Uri.parse(url))).statusCode, 404);
    },
  );

  test('the address of an extension server is not kept for later', () async {
    await add(1, ItemType.anime);
    gate = Completer();
    final running = build();
    await running.start();
    await untilGlitch(() => hits.isNotEmpty);
    expect(downloadRepository.getById(1)!.transferPlan, null);
    gate!.complete();
    await running.idle();
    expect(stage(1), DownloadStageGlitch.complete);
  });

  test('pausing while pages arrive stops the local upscale too', () async {
    final running = await receiving();
    running.pause();
    gate!.complete();
    await running.idle();
    expect(stage(1), DownloadStageGlitch.queued);
    expect(events, isEmpty);
    running.resume();
    await running.idle();
    expect(stage(1), DownloadStageGlitch.complete);
    expect(events, ['upscale pages 3', 'images 3', 'series']);
  });

  test('cancelling while pages arrive stops the local upscale too', () async {
    final running = await receiving();
    await downloadRepository.deleteAll([1]);
    running.cancel(1);
    gate!.complete();
    await running.idle();
    expect(downloadRepository.getById(1), null);
    expect(events, isEmpty);
  });

  test(
    'a page that fails to arrive stops the local upscale until the retry',
    () async {
      mode = MangaUpscaleModeGlitch.realcugan;
      refused.add('/p2?t=1');
      await add(1, ItemType.manga);
      final running = build();
      await running.start();
      await running.idle();
      expect(stage(1), DownloadStageGlitch.waiting);
      expect(events, isEmpty);
      token = 2;
      clock = clock.add(const Duration(minutes: 1));
      running.wake();
      await running.idle();
      expect(stage(1), DownloadStageGlitch.complete);
      expect(events, ['upscale pages 3', 'images 3', 'series']);
      expect(fresh.sublist(fresh.length - 3), everyElement(true));
    },
  );

  test(
    'a novel source that never answers frees the slot and is retried',
    () async {
      await add(1, ItemType.novel);
      novelHold = Completer<String>();
      final running = build();
      await running.start();
      await running.idle();
      expect(stage(1), DownloadStageGlitch.waiting);
      expect(downloadRepository.getById(1)!.detail, startsWith('retry'));
      expect(running.activeCount, 0);
    },
  );

  test('a novel chapter is written whole', () async {
    await add(1, ItemType.novel);
    final running = build();
    await running.start();
    await running.idle();
    expect(stage(1), DownloadStageGlitch.complete);
    expect(
      File('${root.path}/Series/Chapter 1/Chapter 1.html').readAsStringSync(),
      '<p>text</p>',
    );
  });
}
