import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/glitch/models/download_job_glitch.dart';
import 'package:mangayomi/glitch/repositories/download_store_glitch.dart';
import 'package:mangayomi/glitch/services/download_engine/engine_glitch.dart';
import 'package:mangayomi/glitch/services/download_engine/fetch_glitch.dart';
import 'package:mangayomi/glitch/services/download_engine/ios_transport_glitch.dart';
import 'package:mangayomi/glitch/services/download_engine/transport_glitch.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/page.dart';
import 'package:mangayomi/repositories/download_repository.dart';
import 'package:mangayomi/services/download_manager/download_queue_order.dart';
import 'package:http/http.dart' as http;

import '../../repositories/download_queue_database_glitch.dart';
import 'wait_glitch.dart';

void main() {
  final database = DownloadQueueDatabaseGlitch();
  const channel = MethodChannel('test/ios-downloads');
  late Map<String, Map<String, dynamic>> records;
  late Map<int, Completer<void>> holds;
  late List<MethodCall> calls;
  late Directory root;
  late IosDownloadTransportGlitch transport;
  var runtime = false;
  DownloadEngineGlitch? engine;
  late TestDefaultBinaryMessenger messenger;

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
        ),
      );
      final chapter = Chapter(id: id, mangaId: 1, name: 'Chapter $id');
      isar.chapters.putSync(chapter);
      chapter.manga.value = isar.mangas.getSync(1);
      chapter.manga.saveSync();
    });
    await downloadRepository.enqueue(isar.chapters.getSync(id)!);
  }

  Future<void> native(String method, [Object? arguments]) =>
      messenger.handlePlatformMessage(
        channel.name,
        const StandardMethodCodec().encodeMethodCall(
          MethodCall(method, arguments),
        ),
        (_) {},
      );

  DownloadFetchGlitch fetch() => DownloadFetchGlitch(
    http.Client(),
    cancelled: () => false,
    onCancel: (_) => () {},
  );

  DownloadEngineGlitch build() {
    final running = engine = DownloadEngineGlitch(
      limits: () => (concurrent: 2, delaySeconds: 0, wifiOnly: false),
      network: () => (online: true, unmetered: true),
      canStart: (planned) => planned || transport.canStart,
      runner: (run) async {
        await run.stage(DownloadStageGlitch.transferring);
        final hold = holds[run.job.id];
        if (hold != null) await hold.future;
        await transport.transfer(
          DownloadTransferGlitch(
            kind: 'images',
            id: run.job.id,
            generation: run.job.generation,
            title: 'Chapter',
            series: 'Series',
            files: [
              for (var i = 0; i < 2; i++)
                PageUrl(
                  'https://h/${run.job.id}/$i',
                  fileName: '${root.path}/${run.job.id}/00$i',
                ),
            ],
          ),
          fetch(),
          run.progress,
        );
      },
    );
    running.onCompleted = transport.completed;
    transport.attach(running);
    return running;
  }

  DownloadStageGlitch stage(int id) =>
      DownloadStageGlitch.of(downloadRepository.getById(id)!);

  setUp(() async {
    root = await Directory.systemTemp.createTemp('ios-transport-glitch-');
    messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    records = {};
    holds = {};
    calls = [];
    runtime = false;
    transport = IosDownloadTransportGlitch(channel: channel, supported: true);
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      final args = (call.arguments as Map?) ?? const {};
      final id = args['id'] as String?;
      switch (call.method) {
        case 'status':
          return records[id];
        case 'snapshot':
          return records.values.toList();
        case 'enqueue':
          return records[id!] = {
            'id': id,
            'generation': args['generation'],
            'state': 'transferring',
            'done': 0,
            'total': (args['pages'] as List).length,
            'progress': 0.0,
          };
        case 'ack':
        case 'cancel':
          records.remove(id);
          return null;
        case 'preparation':
          return runtime;
        default:
          return null;
      }
    });
  });

  tearDown(() async {
    if (engine case final current?) transport.detach(current);
    await engine?.close();
    engine = null;
    messenger.setMockMethodCallHandler(channel, null);
    await root.delete(recursive: true);
  });

  test(
    'chapters are handed over without holding a slot and finish on return',
    () async {
      for (final id in [1, 2, 3]) {
        await add(id);
      }
      final running = build();
      await running.start();
      await running.idle();
      expect([1, 2, 3].map(stage), everyElement(DownloadStageGlitch.handed));
      expect(running.activeCount, 0);
      expect(calls.where((call) => call.method == 'enqueue').length, 3);
      records['2']!
        ..['progress'] = 1.0
        ..['done'] = 1;
      await native('changed');
      await untilGlitch(() => downloadRepository.getById(2)!.succeeded == 50);
      expect(downloadRepository.getById(2)!.succeeded, 50);
      records['2']!['state'] = 'complete';
      await native('changed');
      await untilGlitch(() => stage(2) == DownloadStageGlitch.complete);
      await running.idle();
      expect(stage(2), DownloadStageGlitch.complete);
      expect(stage(1), DownloadStageGlitch.handed);
      expect(records.containsKey('2'), false);
    },
  );

  test(
    'a native failure is cleared and retried; a refused address re-prepares',
    () async {
      await add(1);
      final running = build();
      await running.start();
      await running.idle();
      await running.store.plan(
        1,
        downloadRepository.getById(1)!.generation,
        'p',
      );
      records['1']!
        ..['state'] = 'failed'
        ..['error'] = 'HTTP 403'
        ..['httpStatus'] = 403;
      await native('changed');
      await untilGlitch(() => stage(1) == DownloadStageGlitch.waiting);
      await running.idle();
      expect(stage(1), DownloadStageGlitch.waiting);
      expect(downloadRepository.getById(1)!.detail, startsWith('retry'));
      expect(downloadRepository.getById(1)!.transferPlan, null);
      expect(records.containsKey('1'), false);
    },
  );

  test(
    'an expired address re-prepares and a rate limit keeps the plan',
    () async {
      await add(1);
      final running = build();
      await running.start();
      await running.idle();
      for (final (status, kept) in [(404, false), (429, true)]) {
        await running.store.plan(
          1,
          downloadRepository.getById(1)!.generation,
          'p',
        );
        records['1']!
          ..['state'] = 'failed'
          ..['error'] = 'HTTP $status'
          ..['httpStatus'] = status;
        await native('changed');
        await untilGlitch(() => stage(1) == DownloadStageGlitch.waiting);
        await running.idle();
        expect(downloadRepository.getById(1)!.transferPlan, kept ? 'p' : null);
        records['1'] = {
          'id': '1',
          'generation': downloadRepository.getById(1)!.generation,
          'state': 'transferring',
          'done': 0,
          'total': 1,
          'progress': 0.0,
        };
        await running.store.stage(
          1,
          downloadRepository.getById(1)!.generation,
          DownloadStageGlitch.handed,
        );
      }
    },
  );

  test(
    'a restart hands the same record over again without a second enqueue',
    () async {
      await add(1);
      final first = build();
      await first.start();
      await first.idle();
      transport.detach(first);
      await first.close();
      engine = null;
      final second = build();
      transport.detach(first);
      await second.start();
      await second.idle();
      final snapshots = calls.where((c) => c.method == 'snapshot').length;
      await native('changed');
      await untilGlitch(
        () => calls.where((c) => c.method == 'snapshot').length > snapshots,
      );
      WidgetsBinding.instance.handleAppLifecycleStateChanged(
        AppLifecycleState.paused,
      );
      WidgetsBinding.instance.handleAppLifecycleStateChanged(
        AppLifecycleState.resumed,
      );
      await untilGlitch(
        () =>
            calls.where((c) => c.method == 'snapshot').length >= snapshots + 2,
      );
      await second.idle();
      expect(
        calls.where((c) => c.method == 'snapshot'),
        hasLength(snapshots + 2),
      );
      expect(stage(1), DownloadStageGlitch.handed);
      expect(calls.where((call) => call.method == 'enqueue').length, 1);
    },
  );

  test(
    'an HLS episode registers its segments with keys for a native merge',
    () async {
      HttpOverrides.global = null;
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      var reversed = false;
      server.listen((request) async {
        if (request.uri.path == '/key') {
          request.response.add(List.generate(16, (i) => i));
        } else {
          request.response.write(
            '#EXTM3U\n#EXT-X-KEY:METHOD=AES-128,URI="key"\n'
            '#EXTINF:4,\n${reversed ? "b" : "a"}.ts\n'
            '#EXTINF:4,\n${reversed ? "a" : "b"}.ts\n#EXT-X-ENDLIST\n',
          );
        }
        await request.response.close();
      });
      final temp = Directory('${root.path}/.tmp')..createSync();
      DownloadTransferGlitch episode(String query) => DownloadTransferGlitch(
        kind: 'hls',
        id: 9,
        generation: 4,
        temp: temp,
        files: [
          PageUrl(
            'http://127.0.0.1:${server.port}/index.m3u8?$query',
            fileName: '${root.path}/e.mp4',
          ),
        ],
      );
      Future<void> hand(String query) async {
        records.clear();
        calls.clear();
        await expectLater(
          transport.transfer(episode(query), fetch(), (_) {}),
          throwsA(isA<DownloadHandedGlitch>()),
        );
      }

      await hand('q=720&sig=old');
      final first = File('${temp.path}/TS_1.ts')
        ..writeAsBytesSync([0x47, 1, 2]);
      await hand('q=720&sig=fresh');
      final enqueue = calls.singleWhere((call) => call.method == 'enqueue');
      final args = enqueue.arguments as Map;
      expect(
        (args['pages'] as List).single['fileName'],
        endsWith('TS_2.ts.raw'),
      );
      expect((args['pages'] as List).single['kind'], 'file');
      expect(args['alreadyDone'], 1);
      final merge = args['merge'] as Map;
      expect(merge['output'], '${root.path}/e.mp4');
      expect(merge['directory'], temp.path);
      final segments = merge['segments'] as List;
      expect(segments[0], {'name': 'TS_1.ts'});
      expect(segments[1]['name'], 'TS_2.ts.raw');
      expect(segments[1]['key'], isNotNull);
      expect(segments[1]['iv'], isNotNull);
      expect(File('${temp.path}/manifest-glitch.json').existsSync(), true);
      final raw = File('${temp.path}/TS_2.ts.raw')..writeAsBytesSync([42]);
      await hand('q=1080&sig=fresh');
      expect(first.existsSync(), false);
      expect(raw.existsSync(), false);
      raw.writeAsBytesSync([42]);
      reversed = true;
      await hand('q=1080&sig=fresh');
      expect(raw.existsSync(), false);
      expect(
        calls.singleWhere((c) => c.method == 'enqueue').arguments['pages'],
        hasLength(2),
      );
    },
  );

  test('a resumed CBZ registers every page in '
      'order, and a chapter with every page registers nothing', () async {
    final pages = [
      for (var i = 0; i < 10; i++)
        PageUrl('https://h/5/$i', fileName: '${root.path}/5/00$i'),
    ];
    void receive(PageUrl page) {
      File('${page.fileName}.jpg')
        ..createSync(recursive: true)
        ..writeAsBytesSync([0xff, 0xd8, 0xff, 1]);
      File('${page.fileName}.complete-glitch').writeAsStringSync(
        jsonEncode({'url': page.url, 'size': 4, 'extension': '.jpg'}),
      );
    }

    for (final index in [0, 4, 9]) {
      receive(pages[index]);
    }
    DownloadTransferGlitch transfer(int id, bool archive) =>
        DownloadTransferGlitch(
          kind: 'images',
          id: id,
          generation: 2,
          archive: archive
              ? (
                  path: '${root.path}/5.cbz',
                  directory: '${root.path}/5',
                  comicInfo: null,
                )
              : null,
          files: pages,
        );
    for (final (id, archive) in [(5, true), (6, false)]) {
      await expectLater(
        transport.transfer(transfer(id, archive), fetch(), (_) {}),
        throwsA(isA<DownloadHandedGlitch>()),
      );
      final args =
          calls.lastWhere((call) => call.method == 'enqueue').arguments as Map;
      expect(
        [for (final page in args['pages'] as List) page['fileName']],
        [
          for (var i = 0; i < pages.length; i++)
            if (archive || ![0, 4, 9].contains(i)) pages[i].fileName,
        ],
      );
      expect(args['alreadyDone'], archive ? 0 : 3);
      expect(args.containsKey('archive'), archive);
    }
    pages.forEach(receive);
    await expectLater(
      transport.transfer(transfer(5, true), fetch(), (_) {}),
      throwsA(isA<DownloadHandedGlitch>()),
    );
    records['5']!['state'] = 'failed';
    await expectLater(
      transport.transfer(transfer(5, true), fetch(), (_) {}),
      throwsStateError,
    );
    expect(records, isNot(contains('5')));
    await transport.transfer(transfer(5, true), fetch(), (_) {});
    expect(calls.where((call) => call.method == 'enqueue').length, 2);
    expect(Directory('${root.path}/5').listSync().length, 20);
  });

  test('an assistant result archive is handed over as a file', () async {
    final transfer = DownloadTransferGlitch(
      kind: 'file',
      id: 11,
      generation: 2,
      files: [
        PageUrl(
          'http://127.0.0.1:1/v1/download/job/k/result',
          fileName: '${root.path}/.glitch-assistant.zip',
        ),
      ],
    );
    await expectLater(
      transport.transfer(transfer, fetch(), (_) {}),
      throwsA(isA<DownloadHandedGlitch>()),
    );
    final args =
        calls.singleWhere((call) => call.method == 'enqueue').arguments as Map;
    expect((args['pages'] as List).single['kind'], 'file');
  });

  test(
    'a prepared chapter is handed over even while the app is behind',
    () async {
      await add(1);
      await const DownloadStoreGlitch().plan(
        1,
        downloadRepository.getById(1)!.generation,
        'plan',
      );
      transport.didChangeAppLifecycleState(AppLifecycleState.paused);
      final running = build();
      await running.start();
      await running.idle();
      expect(stage(1), DownloadStageGlitch.handed);
    },
  );

  test('the preparation runtime counts chapters that run or can run, not '
      'those handed over or backed off', () async {
    for (final id in [1, 2, 3]) {
      await add(id);
    }
    holds[1] = Completer<void>();
    final running = build();
    await running.store.wait(
      3,
      downloadRepository.getById(3)!.generation,
      DownloadWaitGlitch.retry,
      retryAt: DateTime.now()
          .add(const Duration(hours: 1))
          .millisecondsSinceEpoch,
    );
    Map<dynamic, dynamic> last() =>
        calls.lastWhere((call) => call.method == 'preparation').arguments
            as Map;
    await running.start();
    await untilGlitch(
      () =>
          calls.any((call) => call.method == 'preparation') &&
          last()['remaining'] == 2 &&
          last()['total'] == 3,
    );
    holds[1]!.complete();
    await untilGlitch(
      () => [1, 2].every((id) => stage(id) == DownloadStageGlitch.handed),
    );
    await running.idle();
    await untilGlitch(() => last()['remaining'] == 0);
    expect(last()['total'], 3);
  });

  test('a queue reorder reaches the chapters already handed over', () async {
    for (final id in [1, 2, 3]) {
      await add(id);
    }
    final running = build();
    await running.start();
    await untilGlitch(
      () => [1, 2, 3].every((id) => stage(id) == DownloadStageGlitch.handed),
    );
    await running.idle();
    await DownloadQueueOrder.setOrder([3, 1, 2]);
    running.wake();
    await untilGlitch(
      () => calls.any(
        (call) =>
            call.method == 'reorder' &&
            '${(call.arguments as Map)['ids']}' == '[3, 1, 2]',
      ),
    );
  });

  test('a loopback origin, the local torrent server, is not handed to the '
      'system session', () {
    DownloadTransferGlitch episode(String url) => DownloadTransferGlitch(
      kind: 'video',
      id: 5,
      files: [PageUrl(url, fileName: '${root.path}/e.mp4')],
    );
    expect(transport.accepts(episode('https://h/e.mp4')), true);
    expect(transport.accepts(episode('http://127.0.0.1:8080/e.mp4')), false);
    expect(transport.accepts(episode('http://localhost:8080/e.mp4')), false);
  });

  test('nothing new starts in the background without runtime', () async {
    await add(1);
    transport.didChangeAppLifecycleState(AppLifecycleState.paused);
    final running = build();
    await running.start();
    await running.idle();
    expect(stage(1), DownloadStageGlitch.waiting);
    expect(downloadRepository.getById(1)!.detail, 'app');
    runtime = true;
    await native('runtimeChanged', true);
    await running.idle();
    expect(stage(1), DownloadStageGlitch.handed);
  });
}
