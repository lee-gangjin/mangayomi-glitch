import 'dart:async';

import 'package:mangayomi/glitch/services/translate/assistant_context_glitch.dart';

import 'package:mangayomi/glitch/services/translate/page_translate_glitch.dart';
import 'package:mangayomi/glitch/services/translate/delegated_image_glitch.dart';

import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/io_client.dart';
import 'package:mangayomi/glitch/models/download_job_glitch.dart';
import 'package:mangayomi/glitch/services/download_engine/assistant_transport_glitch.dart';
import 'package:mangayomi/glitch/services/download_engine/engine_glitch.dart';
import 'package:mangayomi/glitch/services/download_engine/fetch_glitch.dart';
import 'package:mangayomi/glitch/services/download_engine/transport_glitch.dart';
import 'package:mangayomi/glitch/services/download_manager/download_receipt_glitch.dart';
import 'package:mangayomi/glitch/services/translate/assistant_client_glitch.dart';
import 'package:mangayomi/glitch/services/translate/download_translate_glitch.dart';
import 'package:mangayomi/glitch/services/upscale/remote_upscale_glitch.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/page.dart';
import 'package:mangayomi/models/video.dart';
import 'package:mangayomi/repositories/download_repository.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import '../../repositories/download_queue_database_glitch.dart';
import 'wait_glitch.dart';

class _Paths extends PathProviderPlatform {
  _Paths(this.path);
  final String path;
  @override
  Future<String?> getApplicationSupportPath() async => path;
}

void main() {
  final database = DownloadQueueDatabaseGlitch();
  late HttpServer server;
  late Directory root;
  late Map<String, Map<String, Object?>> jobs;
  late List<Map<String, dynamic>> puts;
  late int deletes;
  late bool healthy, enabled;
  late bool networkSupported;
  Map<String, Object?>? networkSettings;
  late List<String> kinds, post, logs;
  bool? pageOcr, translateReady;
  Completer<void>? imageTranslationsReady;
  late List<int> zipBytes;
  int? putStatus, putsBeforeResult;
  late bool completeOnPoll;
  late int statusInFlight, statusPeak;
  late Duration statusDelay;
  Completer<void>? lateMissing;
  late RemoteUpscaleConfigGlitch config;
  late AssistantDownloadTransportGlitch assistant;
  late List<DownloadTransportGlitch> transports;
  DownloadEngineGlitch? engine;
  final resultBytes = List<int>.generate(3000, (i) => i % 251);
  final png = [
    0x89,
    0x50,
    0x4e,
    0x47,
    0x0d,
    0x0a,
    0x1a,
    0x0a,
    ...List.filled(40, 7),
  ];
  final jpeg = [0xff, 0xd8, 0xff, 0xe0, ...List.filled(40, 9)];
  Map<String, Object?> note(String text) => {
    'blocks': [
      {
        'rect': [0.1, 0.2, 0.3, 0.4],
        'text': text,
        'plain': false,
        'translation': '$text!',
      },
    ],
    'engine': 'paddle-nova',
    'cached': false,
    'page_hash': 'a' * 64,
    'model': 'gemma4-e4b',
  };
  List<int> zip(List<String> notes) {
    final archive = Archive()
      ..addFile(ArchiveFile.bytes('0001.png', png))
      ..addFile(ArchiveFile.bytes('0002.jpg', jpeg));
    for (final (index, text) in notes.indexed) {
      if (text.isEmpty) continue;
      archive.addFile(
        ArchiveFile.string(
          '000${index + 1}.json',
          jsonEncode(text == 'bad' ? {'blocks': 1} : note(text)),
        ),
      );
    }
    return ZipEncoder().encode(archive);
  }

  const translate = (
    delegated: null,
    source: 'ja',
    target: 'ko',
    ocr: 'assistant:nova',
    series: 's/Series',
    chapter: 'Chapter 12',
  );
  final originBytes = List<int>.filled(2000, 7);
  const key16 = '00112233445566778899aabbccddeeff';

  String origin(String path) => 'http://127.0.0.1:${server.port}/origin/$path';
  String output(int id) => '${root.path}/Series/Episode $id.mp4';

  Future<void> add(int id) async {
    final isar = database.isar;
    isar.writeTxnSync(() {
      isar.mangas.putSync(
        Manga(
          id: 1,
          source: 's',
          author: '',
          artist: '',
          genre: const [],
          imageUrl: '',
          lang: 'en',
          link: '',
          name: 'Series',
          status: Status.ongoing,
          description: '',
          sourceId: 1,
          itemType: ItemType.anime,
        ),
      );
      final chapter = Chapter(id: id, mangaId: 1, name: 'Episode $id');
      isar.chapters.putSync(chapter);
      chapter.manga.value = isar.mangas.getSync(1);
      chapter.manga.saveSync();
    });
    await downloadRepository.enqueue(isar.chapters.getSync(id)!);
  }

  DownloadFetchGlitch fetch() => DownloadFetchGlitch(
    IOClient(HttpClient()),
    cancelled: () => false,
    onCancel: (_) => () {},
    pause: (_, {retryAfter}) => Duration.zero,
  );

  DownloadTransferGlitch hls(int id, int generation) => DownloadTransferGlitch(
    kind: 'hls',
    id: id,
    generation: generation,
    identity: 'identity-$id',
    title: 'Episode $id',
    temp: Directory('${root.path}/Series/.tmp-$id'),
    files: [
      PageUrl(
        origin('master.m3u8'),
        headers: const {
          'Referer': 'https://site.example/',
          'X-Hls-Key': key16,
          'x-glitch-exit': 'assistant',
        },
        fileName: output(id),
      ),
    ],
  );

  DownloadTransferGlitch images(
    int id,
    int generation, {
    DownloadTranslateRequestGlitch? translate,
  }) => DownloadTransferGlitch(
    kind: 'images',
    id: id,
    generation: generation,
    identity: 'identity-$id',
    title: 'Chapter $id',
    translate: translate,
    files: [
      for (final (index, name) in ['p1.png', 'p2.jpg'].indexed)
        PageUrl(
          origin(name),
          fileName: '${root.path}/Series/Chapter $id/00$index',
        ),
    ],
  );

  DownloadTransferGlitch translated(int id, int generation) =>
      images(id, generation, translate: translate);

  Future<File> cache(String path) async => File(
    '${root.path}/glitch_translate/${sha256.convert(utf8.encode(jsonEncode([
      'page-v2',
      '${await sha256.bind(File(path).openRead()).first}',
      'ja',
      'ko',
      'assistant:nova',
      jsonEncode([config.url, 's/Series']),
    ])))}.json',
  );

  DownloadTransferGlitch video(int id, int generation) =>
      DownloadTransferGlitch(
        kind: 'video',
        id: id,
        generation: generation,
        identity: 'identity-$id',
        title: 'Episode $id',
        files: [PageUrl(origin('video.mp4'), fileName: output(id))],
      );

  void connect(Duration interval) {
    assistant = AssistantDownloadTransportGlitch(
      fallbacks: () => transports,
      config: () => config,
      enabled: () => enabled,
      log: logs.add,
      network: () => networkSettings,
      loopback: (_) => false,
      interval: interval,
    );
    transports = [assistant, const DartDownloadTransportGlitch()];
  }

  DownloadEngineGlitch build(
    DownloadTransferGlitch Function(int id, int generation) transfer,
  ) {
    final running = engine = DownloadEngineGlitch(
      limits: () => (concurrent: 2, delaySeconds: 0, wifiOnly: false),
      network: () => (online: true, unmetered: true),
      runner: (run) async {
        await run.stage(DownloadStageGlitch.transferring);
        final item = transfer(run.job.id, run.job.generation);
        final transport = transports.firstWhere((t) => t.accepts(item));
        await transport.transfer(item, fetch(), run.progress);
      },
    );
    assistant.attach(running);
    return running;
  }

  DownloadStageGlitch stage(int id) =>
      DownloadStageGlitch.of(downloadRepository.getById(id)!);

  setUpAll(() {
    HttpOverrides.global = null;
    assistantClientResetGlitch();
  });

  late PathProviderPlatform paths;
  setUp(() async {
    root = await Directory.systemTemp.createTemp('assistant-transport-');
    paths = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _Paths(root.path);
    zipBytes = zip(const []);
    post = ['translate'];
    logs = [];
    pageOcr = translateReady = null;
    imageTranslationsReady = null;
    jobs = {};
    puts = [];
    deletes = 0;
    healthy = true;
    networkSupported = true;
    networkSettings = null;
    kinds = ['video', 'hls', 'images'];
    enabled = true;
    putStatus = null;
    putsBeforeResult = null;
    completeOnPoll = false;
    statusInFlight = statusPeak = 0;
    statusDelay = Duration.zero;
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      final response = request.response;
      final segments = request.uri.pathSegments;
      Future<void> json(int code, Object? body) async {
        response.statusCode = code;
        response.headers.contentType = ContentType.json;
        response.write(jsonEncode(body));
        await response.close();
      }

      switch (request.uri.path) {
        case '/v1/health':
          return json(200, {
            if (healthy)
              'download_jobs': {
                'capacity': 2,
                'kinds': kinds,
                'post': post,
                if (networkSupported) 'network': true,
              },
            'ok': healthy,
            'translate_model': 'gemma4-e4b',
            'translate_context_policies': ['explicit_previous_v1'],
            'page_ocr': ?pageOcr,
            'translate': ?translateReady,
          });
        case '/origin/split.m3u8':
          response.write(
            '#EXTM3U\n#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="a",URI="missing.m3u8"\n#EXT-X-STREAM-INF:BANDWIDTH=1,RESOLUTION=640x360,AUDIO="a"\n720p/index.m3u8\n',
          );
          return response.close();
        case '/origin/master.m3u8':
          response.write(
            '#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=1000\n720p/index.m3u8\n',
          );
          return response.close();
        case '/origin/720p/index.m3u8':
          response.write('#EXTM3U\n#EXTINF:4,\na.ts\n#EXT-X-ENDLIST\n');
          return response.close();
        case '/origin/p1.png':
          response.add(png);
          return response.close();
        case '/origin/p2.jpg':
          response.add(jpeg);
          return response.close();
        case '/origin/sub.srt':
          response.write('1\n00:00:00,000 --> 00:00:01,000\norigin\n');
          return response.close();
        case '/origin/video.mp4':
          response.add(originBytes);
          return response.close();
      }
      if (segments.length < 4 ||
          segments.take(3).join('/') != 'v1/download/job') {
        return json(404, {});
      }
      if (request.headers.value('authorization') != 'Bearer tok') {
        return json(401, {
          'error': {'code': 'unauthorized'},
        });
      }
      final key = segments[3];
      if (segments.length == 6 && segments[4] == 'translation') {
        await imageTranslationsReady?.future;
        final page = int.parse(segments[5]);
        final post =
            puts.singleWhere((p) => p['key'] == key)['post']['translate']
                as Map;
        return json(200, {
          'version': 'image_translation_v1',
          'job_key': key,
          'descriptor_fingerprint': post['descriptor_fingerprint'],
          'page': page,
          'total': 2,
          'prefix_end': page + 1,
          'page_hash': sha256.convert(page == 0 ? png : jpeg).toString(),
          'cached': true,
          'expires_at': DateTime.now().millisecondsSinceEpoch ~/ 1000 + 86400,
          for (final field in [
            'source',
            'target',
            'series',
            'chapter',
            'model',
            'compatibility',
            'context_policy',
            'context_output',
          ])
            field: post[field],
          'previous': page == 0
              ? null
              : {'text': 'source', 'translation': 'target'},
          'blocks': [
            {
              'text': 'source',
              'translation': 'target',
              'plain': true,
              'rect': [.1, .1, .2, .2],
            },
          ],
        });
      }
      if (segments.length == 6 && segments[4] == 'subtitle') {
        final job = jobs[key];
        if (job == null) return json(404, {});
        if (job['state'] != 'complete') return json(409, {});
        final entries = (job['subtitles'] as List?) ?? const [];
        final index = int.parse(segments[5]);
        if (index >= entries.length || entries[index]['state'] != 'complete') {
          return json(404, {});
        }
        response.headers.contentType = ContentType.text;
        response.write('assistant subtitle $index');
        return response.close();
      }
      if (segments.length == 5) {
        final job = jobs[key];
        if (job == null) return json(404, {});
        if (job['state'] != 'complete') return json(409, {});
        putsBeforeResult ??= puts.length;
        final bytes = job['kind'] == 'images' ? zipBytes : resultBytes;
        response.headers.contentType = job['kind'] == 'images'
            ? ContentType('application', 'zip')
            : ContentType('video', 'mp4');
        response.contentLength = bytes.length;
        response.add(bytes);
        return response.close();
      }
      switch (request.method) {
        case 'PUT':
          final body = jsonDecode(
            await utf8.decoder.bind(request).join(),
          ) as Map<String, dynamic>;
          puts.add({'key': key, ...body});
          if (putStatus case final code?) {
            return json(code, {
              'error': {'code': 'storage_full'},
            });
          }
          return json(
            202,
            jobs[key] ??= {
              'state': 'queued',
              'done': 0,
              'total': 0,
              'bytes': 0,
              'kind': body['kind'],
              if (body['post'] != null) 'post': {'translated': 0, 'failed': 0},
              if (body['subtitles'] case final List list)
                'subtitles': [
                  for (final (i, entry) in list.indexed)
                    {
                      'label': entry['label'],
                      'state': i == 0 ? 'complete' : 'failed',
                      if (i == 0) 'size': 20 else 'error': 'origin_http_404',
                    },
                ],
            },
          );
        case 'GET':
          if (lateMissing case final hold?) {
            lateMissing = null;
            await hold.future;
            return json(404, {});
          }
          statusInFlight++;
          statusPeak = max(statusPeak, statusInFlight);
          await Future<void>.delayed(statusDelay);
          statusInFlight--;
          final job = jobs[key];
          if (job != null && completeOnPoll) job['state'] = 'complete';
          return job == null ? json(404, {}) : json(200, job);
        case 'DELETE':
          jobs.remove(key);
          deletes++;
          response.statusCode = 204;
          return response.close();
      }
      return json(405, {});
    });
    config = RemoteUpscaleConfigGlitch(
      enabled: true,
      url: 'http://127.0.0.1:${server.port}',
      token: 'tok',
    );
    connect(const Duration(milliseconds: 50));
  });

  tearDown(() async {
    PathProviderPlatform.instance = paths;
    assistant.detach();
    await engine?.close();
    engine = null;
    await server.close(force: true);
    await root.delete(recursive: true);
  });

  test('the phone network settings travel with the registration', () async {
    networkSettings = {
      'sni_fragments': 3,
      'sni_delay_ms': 2,
      'doh': 'https://cloudflare-dns.com/dns-query',
    };
    await add(1);
    final running = build(hls);
    await running.start();
    await running.idle();
    expect(stage(1), DownloadStageGlitch.handed);
    expect(puts.single['network'], networkSettings);
    expect(logs, isEmpty);
  });

  test('an assistant without network support still takes the job and is '
      'logged once', () async {
    networkSupported = false;
    networkSettings = {'doh': 'https://dns.google/dns-query'};
    await add(1);
    await add(2);
    final running = build(hls);
    await running.start();
    await running.idle();
    expect(stage(1), DownloadStageGlitch.handed);
    expect(stage(2), DownloadStageGlitch.handed);
    expect(puts.length, 2);
    expect(puts.first['network'], networkSettings);
    const warning =
        'Glitch Assistant: assistant without network settings, '
        'SNI-blocked hosts fall back to the phone';
    expect(logs, [warning]);
  });

  test('a split playlist is never sent to a video-only assistant', () async {
    await add(1);
    final item = hls(1, 1);
    item.files[0] = PageUrl(origin('split.m3u8'), fileName: output(1));
    final file = File(output(1))..parent.createSync(recursive: true);
    file.writeAsStringSync('silent');
    await writeDownloadReceipt(item.files.single, file);
    await expectLater(
      assistant.transfer(item, fetch(), (_) {}),
      throwsA(isA<DownloadRetryGlitch>()),
    );
    expect(puts, isEmpty);
    expect(file.readAsStringSync(), 'silent');
    expect(verifiedDownloadFile(item.receiptPage, file), isFalse);
    expect(logs.join(), contains('separate HLS audio'));
  });

  test('an HLS episode is registered by its media playlist, handed over, '
      'and the result comes back through the Dart transport', () async {
    await add(1);
    final running = build(hls);
    await running.start();
    await running.idle();
    expect(stage(1), DownloadStageGlitch.handed);
    expect(running.activeCount, 0);
    expect(assistant.delegated.value, {1});
    final put = puts.single;
    expect(
      put['key'],
      downloadAssistantKeyGlitch('identity-1', hls(1, 1).receiptPage.url),
    );
    expect(put['kind'], 'hls');
    expect(put['url'], origin('720p/index.m3u8'));
    expect(put['title'], 'Episode 1');
    expect(put['headers'], {
      'Referer': 'https://site.example/',
      'X-Hls-Key': key16,
    });
    jobs[put['key']]!
      ..['state'] = 'downloading'
      ..['done'] = 1
      ..['total'] = 2;
    await untilGlitch(() => downloadRepository.getById(1)!.succeeded == 45);
    expect(stage(1), DownloadStageGlitch.handed);
    jobs[put['key']]!['state'] = 'complete';
    await untilGlitch(() => stage(1) == DownloadStageGlitch.complete);
    await running.idle();
    expect(File(output(1)).readAsBytesSync(), resultBytes);
    expect(File('${output(1)}.complete-glitch').existsSync(), true);
    expect(puts.length, 1);
    expect(deletes, 1);
    expect(jobs, isEmpty);
    await untilGlitch(() => assistant.delegated.value.isEmpty);
  });

  test(
    'a hold keeps the remote job and defers its result until release',
    () async {
      await add(1);
      final running = build(video);
      await running.start();
      await running.idle();
      running.hold();
      assistant.suspend();
      jobs[puts.single['key']]!['state'] = 'complete';
      await assistant.poll();
      await running.idle();
      expect(stage(1), DownloadStageGlitch.handed);
      expect(putsBeforeResult, isNull);
      expect(deletes, 0);
      running.release();
      await untilGlitch(() => stage(1) == DownloadStageGlitch.complete);
      await running.idle();
      expect(puts, hasLength(1));
      expect(File(output(1)).readAsBytesSync(), resultBytes);
    },
  );

  test('a delayed 404 cannot remove or requeue the next generation', () async {
    await add(1);
    final running = build(video);
    await running.start();
    await running.idle();
    final first = running.store.row(1)!.generation;
    final hold = lateMissing = Completer<void>();
    final poll = assistant.poll();
    await untilGlitch(() => lateMissing == null);
    await downloadRepository.delete(1);
    jobs.clear();
    await add(1);
    running.wake();
    await running.idle();
    expect(stage(1), DownloadStageGlitch.handed);
    expect(running.store.row(1)!.generation, isNot(first));
    expect(await running.store.returned(1, first), isFalse);
    hold.complete();
    await poll;
    await running.idle();
    expect(assistant.delegated.value, {1});
    expect(stage(1), DownloadStageGlitch.handed);
    expect(puts, hasLength(2));
    expect(deletes, 0);
  });

  test(
    'unchanged polls do not notify rows and completion notifies once',
    () async {
      connect(const Duration(hours: 1));
      await add(1);
      final running = build(video);
      await running.start();
      await running.idle();
      var notifications = 0;
      assistant.delegated.addListener(() => notifications++);
      for (var i = 0; i < 20; i++) {
        await assistant.poll();
      }
      expect(notifications, 0);
      jobs[puts.single['key']]!['state'] = 'complete';
      await assistant.poll();
      await untilGlitch(() => stage(1) == DownloadStageGlitch.complete);
      expect(notifications, 1);
    },
  );

  test('a status response after detach cannot return the handed job', () async {
    connect(const Duration(hours: 1));
    await add(1);
    final running = build(hls);
    await running.start();
    await running.idle();
    statusDelay = const Duration(milliseconds: 100);
    completeOnPoll = true;
    final pending = assistant.poll();
    await untilGlitch(() => statusInFlight == 1);
    assistant.detach();
    await pending;
    expect(stage(1), DownloadStageGlitch.handed);
    expect(deletes, 0);
  });

  test('with delegation on, every waiting chapter is prepared and registered '
      'before the first finished result is fetched', () async {
    for (final id in [1, 2, 3]) {
      await add(id);
    }
    completeOnPoll = true;
    final running = engine = DownloadEngineGlitch(
      limits: () => (concurrent: 1, delaySeconds: 0, wifiOnly: false),
      network: () => (online: true, unmetered: true),
      prepareFirst: () => true,
      runner: (run) async {
        if (!run.job.prepared) {
          if (run.job.id == 2) {
            await untilGlitch(() => stage(1) == DownloadStageGlitch.queued);
          }
          await run.plan('plan');
        }
        await run.stage(DownloadStageGlitch.transferring);
        final item = video(run.job.id, run.job.generation);
        final transport = transports.firstWhere((t) => t.accepts(item));
        await transport.transfer(item, fetch(), run.progress);
      },
    );
    assistant.attach(running);
    await running.start();
    await untilGlitch(
      () => [1, 2, 3].every((id) => stage(id) == DownloadStageGlitch.complete),
    );
    await running.idle();
    expect(puts.map((put) => put['title']), [
      'Episode 1',
      'Episode 2',
      'Episode 3',
    ]);
    expect(putsBeforeResult, 3);
    expect(deletes, 3);
  });

  test('handed rows are polled in parallel, at most six at a time', () async {
    for (var id = 1; id <= 7; id++) {
      await add(id);
    }
    final running = build(video);
    await running.start();
    await untilGlitch(
      () =>
          [for (var id = 1; id <= 7; id++) stage(id)]
              .every((stage) => stage == DownloadStageGlitch.handed),
    );
    statusDelay = const Duration(milliseconds: 100);
    statusPeak = 0;
    await untilGlitch(() => statusPeak >= 2);
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(statusPeak, AssistantDownloadTransportGlitch.pollConcurrency);
    statusDelay = Duration.zero;
    completeOnPoll = true;
    await untilGlitch(
      () =>
          [for (var id = 1; id <= 7; id++) stage(id)]
              .every((stage) => stage == DownloadStageGlitch.complete),
    );
    await running.idle();
  });

  test('a source that refuses the assistant falls back to the phone transport '
      'within the same queue', () async {
    await add(2);
    final running = build(video);
    await running.start();
    await running.idle();
    expect(stage(2), DownloadStageGlitch.handed);
    jobs[puts.single['key']]!
      ..['state'] = 'failed'
      ..['error'] = 'origin_http_403'
      ..['http_status'] = 403;
    await untilGlitch(() => stage(2) == DownloadStageGlitch.complete);
    await running.idle();
    expect(File(output(2)).readAsBytesSync(), originBytes);
    expect(puts.length, 1);
    expect(deletes, 1);
    final generation = downloadRepository.getById(2)!.generation;
    expect(assistant.accepts(video(2, generation)), false);
    expect(assistant.accepts(video(2, generation + 1)), true);
    final original = config;
    config = const RemoteUpscaleConfigGlitch(url: 'https://other.example');
    expect(assistant.accepts(video(2, generation)), true);
    config = original;
    assistant.retainPending({});
    expect(assistant.accepts(video(2, generation)), true);
    expect(assistant.accepts(video(3, 0)), true);
    expect(logs, [
      'Glitch Assistant declined Episode 2: origin_http_403 (HTTP 403)',
    ]);
  });

  test('a rejected registration logs the status and the server reason before '
      'falling back to the phone', () async {
    await add(5);
    putStatus = 400;
    final running = build(video);
    await running.start();
    await untilGlitch(() => stage(5) == DownloadStageGlitch.complete);
    await running.idle();
    expect(File(output(5)).readAsBytesSync(), originBytes);
    expect(logs, [
      'Glitch Assistant declined Episode 5: HTTP 400 storage_full',
    ]);
  });

  test('an expired address re-prepares and other failures back off', () async {
    await add(3);
    final running = build(video);
    await running.start();
    await running.idle();
    await running.store.plan(3, downloadRepository.getById(3)!.generation, 'p');
    jobs[puts.single['key']]!
      ..['state'] = 'failed'
      ..['error'] = 'origin_http_404'
      ..['http_status'] = 404;
    await untilGlitch(() => stage(3) == DownloadStageGlitch.waiting);
    await running.idle();
    expect(downloadRepository.getById(3)!.transferPlan, null);
    expect(downloadRepository.getById(3)!.detail, startsWith('retry'));
    expect(jobs, isEmpty);

    await add(4);
    putStatus = 507;
    running.wake();
    await untilGlitch(() => stage(4) == DownloadStageGlitch.waiting);
    await running.idle();
    expect(downloadRepository.getById(4)!.detail, contains('HTTP 507'));
  });

  test(
    'an unreachable assistant returns the row to the engine for a retry',
    () async {
      await add(7);
      final running = build(video);
      await running.start();
      await running.idle();
      expect(stage(7), DownloadStageGlitch.handed);
      await server.close(force: true);
      await untilGlitch(() => stage(7) == DownloadStageGlitch.waiting);
      await running.idle();
      expect(downloadRepository.getById(7)!.detail, startsWith('retry'));
      expect(assistant.delegated.value, isEmpty);
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    },
  );

  test(
    'a restart adopts the running job without a second registration',
    () async {
      await add(5);
      final first = build(video);
      await first.start();
      await first.idle();
      expect(stage(5), DownloadStageGlitch.handed);
      assistant.detach();
      await first.close();
      engine = null;
      jobs[puts.single['key']]!['state'] = 'downloading';
      assistant = AssistantDownloadTransportGlitch(
        fallbacks: () => transports,
        config: () => config,
        enabled: () => enabled,
        loopback: (_) => false,
        interval: const Duration(milliseconds: 50),
      );
      transports = [assistant, const DartDownloadTransportGlitch()];
      final second = build(video);
      await second.start();
      await second.idle();
      expect(stage(5), DownloadStageGlitch.handed);
      expect(puts.length, 1);
      expect(assistant.delegated.value, {5});
    },
  );

  test('http subtitle tracks are registered with the episode and served back '
      'until the runner releases the job', () async {
    await add(10);
    DownloadTransferGlitch withSubtitles(int id, int generation) =>
        DownloadTransferGlitch(
          kind: 'video',
          id: id,
          generation: generation,
          identity: 'identity-$id',
          title: 'Episode $id',
          subtitles: [
            Track(file: origin('sub.srt'), label: 'English'),
            Track(file: origin('missing.srt'), label: 'Korean'),
            Track(
              file: '1\n00:00:00,000 --> 00:00:01,000\ninline',
              label: 'Inline',
            ),
            Track(file: origin('nolabel.srt'), label: ''),
            Track(
              file: origin('private.srt'),
              label: 'Scoped',
              headers: {'Cookie': 'private'},
            ),
          ],
          files: [PageUrl(origin('video.mp4'), fileName: output(id))],
        );
    final running = build(withSubtitles);
    await running.start();
    await running.idle();
    final put = puts.single;
    expect(put['subtitles'], [
      {'label': 'English', 'url': origin('sub.srt')},
      {'label': 'Korean', 'url': origin('missing.srt')},
    ]);
    jobs[put['key']]!['state'] = 'complete';
    await untilGlitch(() => stage(10) == DownloadStageGlitch.complete);
    await running.idle();
    expect(deletes, 0);
    expect(
      utf8.decode((await assistant.subtitle(10, origin('sub.srt')))!),
      'assistant subtitle 0',
    );
    expect(await assistant.subtitle(10, origin('missing.srt')), null);
    expect(await assistant.subtitle(10, origin('nolabel.srt')), null);
    expect(await assistant.subtitle(11, origin('sub.srt')), null);
    await assistant.release(10);
    expect(deletes, 1);
    expect(jobs, isEmpty);
    await assistant.release(10);
    expect(deletes, 1);
  });

  test('a manga chapter is registered with its page list and the result '
      'archive is unpacked into pages with receipts', () async {
    await add(8);
    final running = build(images);
    await running.start();
    await running.idle();
    expect(stage(8), DownloadStageGlitch.handed);
    final put = puts.single;
    final urls = [origin('p1.png'), origin('p2.jpg')];
    expect(put['kind'], 'images');
    expect(put['urls'], urls);
    expect(put.containsKey('url'), false);
    expect(put.containsKey('post'), false);
    expect(
      put['key'],
      downloadAssistantKeyGlitch(
        'identity-8',
        sha1.convert(utf8.encode(urls.join('\n'))).toString(),
      ),
    );
    jobs[put['key']]!['state'] = 'complete';
    await untilGlitch(() => stage(8) == DownloadStageGlitch.complete);
    await running.idle();
    final chapter = Directory('${root.path}/Series/Chapter 8');
    expect(File('${chapter.path}/000.png').readAsBytesSync(), png);
    expect(File('${chapter.path}/001.jpg').readAsBytesSync(), jpeg);
    expect(File('${chapter.path}/000.complete-glitch').existsSync(), true);
    expect(File('${chapter.path}/001.complete-glitch').existsSync(), true);
    expect(File('${chapter.path}/.glitch-assistant.zip').existsSync(), false);
    expect(
      File('${chapter.path}/.glitch-assistant.zip.complete-glitch')
          .existsSync(),
      false,
    );
    expect(deletes, 1);
    expect(puts.length, 1);
  });

  test('an assistant without page OCR or a translation model is logged once '
      'and still asked', () async {
    pageOcr = false;
    translateReady = false;
    await add(18);
    final running = build(translated);
    await running.start();
    await running.idle();
    expect(puts.single['post'], isNotNull);
    jobs[puts.single['key']]!['state'] = 'complete';
    await untilGlitch(() => stage(18) == DownloadStageGlitch.complete);
    await add(19);
    running.wake();
    await untilGlitch(() => puts.length == 2);
    jobs[puts.last['key']]!['state'] = 'complete';
    await untilGlitch(() => stage(19) == DownloadStageGlitch.complete);
    await running.idle();
    expect(logs, [
      'Glitch Assistant translate: page OCR and translation model not installed',
    ]);
  });

  test('a chapter with translation settings asks for translate post-processing '
      'and page notes in the archive stay with the assistant', () async {
    zipBytes = zip(['おい', 'bad']);
    await add(12);
    final running = build(translated);
    await running.start();
    await running.idle();
    final put = puts.single;
    expect(put['post'], {
      'translate': {
        'source': 'ja',
        'target': 'ko',
        'series': 's/Series',
        'chapter': 'Chapter 12',
      },
    });
    jobs[put['key']]!['state'] = 'complete';
    await untilGlitch(() => stage(12) == DownloadStageGlitch.complete);
    await running.idle();
    final chapter = Directory('${root.path}/Series/Chapter 12');
    expect(File('${chapter.path}/000.png').readAsBytesSync(), png);
    expect(File('${chapter.path}/001.jpg').readAsBytesSync(), jpeg);
    expect(
      chapter.listSync().whereType<File>().map((f) => f.path),
      isNot(contains(endsWith('.json'))),
    );
    expect(await (await cache('${chapter.path}/000.png')).exists(), false);
    expect(
      await (await downloadTranslationMarkerGlitch(
        12,
        source: 'ja',
        target: 'ko',
        ocr: 'assistant:nova',
        assistant: config.url,
      )).exists(),
      false,
    );
  });

  test(
    'delegated ZIP pages remain readable offline after job deletion',
    () async {
      zipBytes = zip(['source', 'source']);
      await add(12);
      imageTranslationsReady = Completer<void>();
      final chapter = database.isar.chapters.getSync(12)!;
      final delegated = DelegatedImageGlitch(
        chapter,
        const PageTranslateSettingGlitch(
          translator: 'assistant',
          ocr: 'assistant:nova',
        ),
        'ja',
        'ko',
        's/Series',
        'Chapter 12',
        config,
        {
          'translate_model': 'gemma4-e4b',
          'translate_context_policies': ['explicit_previous_v1'],
          'download_image_translation': {'wait_timeout_ms': 1000},
        },
      );
      final running = build(
        (id, generation) => images(
          id,
          generation,
          translate: (
            source: 'ja',
            target: 'ko',
            ocr: 'assistant:nova',
            series: 's/Series',
            chapter: 'Chapter 12',
            delegated: delegated,
          ),
        ),
      );
      await running.start();
      await running.idle();
      final put = puts.single;
      expect(put['post']['translate']['contract'], 'image_translation_v1');
      expect(
        put['post']['translate']['descriptor_fingerprint'],
        matches(RegExp(r'^[a-f0-9]{64}$')),
      );
      jobs[put['key']]!['state'] = 'complete';
      await untilGlitch(() => stage(12) == DownloadStageGlitch.complete);
      await running.idle();
      expect(
        jobs.containsKey(put['key']),
        true,
        reason: 'ZIP completion must not DELETE pending translations',
      );
      imageTranslationsReady!.complete();
      await untilGlitch(() => !jobs.containsKey(put['key']));
      expect((await delegated.read())!['pages'], hasLength(2));
      final oldConfig = RemoteUpscaleConfigStoreGlitch.current;
      RemoteUpscaleConfigStoreGlitch.current = config;
      addTearDown(() {
        RemoteUpscaleConfigStoreGlitch.current = oldConfig;
        resetAssistantContextHealthGlitch();
      });
      await assistantContextHealthGlitch(config.url, config.token);
      healthy = false;
      resetAssistantContextHealthGlitch();
      Future<String> lookup(int page) async {
        final file = page == 0 ? '000.png' : '001.jpg';
        final result = await translatePageGlitch(
          '${root.path}/Series/Chapter 12/$file',
          source: 'ja',
          target: 'ko',
          ocr: 'assistant:nova',
          translator: 'assistant',
          series: 's/Series',
          chapter: 'Chapter 12',
          contextChapter: chapter,
          page: page,
          pageCount: 2,
          cacheOwner: delegated.owner,
        );
        return result.single.target;
      }

      expect(await Future.wait([lookup(1), lookup(0), lookup(1)]), [
        'target',
        'target',
        'target',
      ]);
    },
  );

  test('a queued job the assistant already holds without translate is '
      'registered again with it', () async {
    await add(14);
    final urls = [origin('p1.png'), origin('p2.jpg')];
    final key = downloadAssistantKeyGlitch(
      'identity-14',
      sha1.convert(utf8.encode(urls.join('\n'))).toString(),
    );
    jobs[key] = {'state': 'queued', 'done': 0, 'total': 0, 'bytes': 0};
    final running = build(translated);
    await running.start();
    await running.idle();
    expect(stage(14), DownloadStageGlitch.handed);
    expect(deletes, 1);
    expect(puts.single['key'], key);
    expect(puts.single['post'], isNotNull);
    jobs[key]!['state'] = 'complete';
    await untilGlitch(() => stage(14) == DownloadStageGlitch.complete);
    await running.idle();
    expect(puts.length, 1);
    expect(deletes, 2);
  });

  test('a complete job without translate is fetched as it is', () async {
    await add(15);
    final urls = [origin('p1.png'), origin('p2.jpg')];
    final key = downloadAssistantKeyGlitch(
      'identity-15',
      sha1.convert(utf8.encode(urls.join('\n'))).toString(),
    );
    jobs[key] = {'state': 'complete', 'kind': 'images'};
    final running = build(translated);
    await running.start();
    await untilGlitch(() => stage(15) == DownloadStageGlitch.complete);
    await running.idle();
    expect(puts, isEmpty);
    expect(
      File('${root.path}/Series/Chapter 15/000.png').readAsBytesSync(),
      png,
    );
    expect(deletes, 1);
  });

  test('a virtual text page keeps the chapter on the device', () {
    final files = [PageUrl('https://example.org/cover.png')];
    final job = DownloadTransferGlitch(kind: 'images', files: files, id: 42);
    expect(assistant.accepts(job), isTrue);
    files.add(PageUrl('http://tachiyomi-lib-textinterceptor/Title/Caption'));
    expect(assistant.accepts(job), isFalse);
  });

  test('an assistant without translate post-processing gets a plain images '
      'job and the phone keeps its own translation path', () async {
    post = [];
    await add(14);
    final running = build(translated);
    await running.start();
    await running.idle();
    expect(puts.single.containsKey('post'), false);
    jobs[puts.single['key']]!['state'] = 'complete';
    await untilGlitch(() => stage(14) == DownloadStageGlitch.complete);
    await running.idle();
    expect(Directory('${root.path}/glitch_translate').existsSync(), false);
  });

  test(
    'an assistant without the images kind leaves manga to the phone',
    () async {
      kinds = ['video', 'hls'];
      await add(9);
      final running = build(images);
      await running.start();
      await running.idle();
      expect(stage(9), DownloadStageGlitch.complete);
      expect(puts, isEmpty);
      expect(
        File('${root.path}/Series/Chapter 9/000.png').readAsBytesSync(),
        png,
      );
      expect(assistant.accepts(video(9, 0)), true);
    },
  );

  test('the switch, the assistant settings, the kind and the exit node gate '
      'acceptance; a missing capability falls through to the phone', () async {
    expect(assistant.accepts(video(6, 0)), true);
    enabled = false;
    expect(assistant.accepts(video(6, 0)), false);
    enabled = true;
    config = const RemoteUpscaleConfigGlitch(enabled: true, url: 'http://a');
    expect(assistant.accepts(video(6, 0)), true);
    config = const RemoteUpscaleConfigGlitch(enabled: false, url: 'http://a');
    expect(assistant.accepts(video(6, 0)), true);
    config = const RemoteUpscaleConfigGlitch(enabled: true, url: ' ');
    expect(assistant.accepts(video(6, 0)), false);
    config = RemoteUpscaleConfigGlitch(
      enabled: true,
      url: 'http://127.0.0.1:${server.port}',
      token: 'tok',
    );
    expect(
      assistant.accepts(
        DownloadTransferGlitch(
          kind: 'novel',
          id: 6,
          files: [PageUrl(origin('a'), fileName: output(6))],
        ),
      ),
      false,
    );
    expect(
      assistant.accepts(
        DownloadTransferGlitch(
          kind: 'video',
          id: 6,
          title: 'Episode 6',
          files: [
            PageUrl(
              origin('video.mp4'),
              headers: const {'x-glitch-exit': 'node:home'},
              fileName: output(6),
            ),
          ],
        ),
      ),
      false,
    );
    expect(assistant.accepts(video(0, 0)), false);
    expect(
      AssistantDownloadTransportGlitch(
        fallbacks: () => transports,
        config: () => config,
        enabled: () => enabled,
        log: logs.add,
      ).accepts(video(6, 0)),
      false,
    );
    expect(logs, [
      'Glitch Assistant skipped Episode 6: exit node:home',
      'Glitch Assistant skipped Episode 6: loopback origin',
    ]);

    healthy = false;
    await add(6);
    final running = build(video);
    await running.start();
    await running.idle();
    expect(stage(6), DownloadStageGlitch.complete);
    expect(File(output(6)).readAsBytesSync(), originBytes);
    expect(puts, isEmpty);
    expect(logs.last, 'Glitch Assistant skipped Episode 6: no video jobs');
  });

  test('an assistant that fails at the origin hands the chapter to the phone '
      'and logs where it failed', () async {
    await add(2);
    final running = build(video);
    await running.start();
    await running.idle();
    expect(stage(2), DownloadStageGlitch.handed);
    jobs[puts.single['key']]!
      ..['state'] = 'failed'
      ..['error'] = 'origin_http_503'
      ..['http_status'] = 503;
    await untilGlitch(() => stage(2) == DownloadStageGlitch.complete);
    await running.idle();
    expect(File(output(2)).readAsBytesSync(), originBytes);
    expect(puts.length, 1);
    expect(logs, [
      'Glitch Assistant declined Episode 2: origin_http_503 (HTTP 503)',
    ]);
  });
}
