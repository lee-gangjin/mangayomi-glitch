import 'dart:async';
import 'dart:isolate';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/glitch/models/download_job_glitch.dart';
import 'package:mangayomi/glitch/services/download_engine/android_service_glitch.dart';
import 'package:mangayomi/glitch/services/download_engine/engine_glitch.dart';
import 'package:mangayomi/glitch/services/engine_workers_glitch.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/repositories/download_repository.dart';

import '../../repositories/download_queue_database_glitch.dart';
import 'wait_glitch.dart';

void _idle(Object? _) => ReceivePort();

void main() {
  final database = DownloadQueueDatabaseGlitch();
  late List<(String, Map<String, Object>?)> calls;
  late Map<int, Completer<void>> gates;
  late DownloadNetworkGlitch network;
  var stops = 0;
  DownloadEngineGlitch? engine;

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

  Future<void> native(String method) => TestDefaultBinaryMessengerBinding
      .instance
      .defaultBinaryMessenger
      .handlePlatformMessage(
        'com.kodjodevf.mangayomi.glitch/downloads',
        const StandardMethodCodec().encodeMethodCall(MethodCall(method)),
        (_) {},
      );

  (DownloadEngineGlitch, DownloadServiceGlitch) build() {
    final running = engine = DownloadEngineGlitch(
      limits: () => (concurrent: 1, delaySeconds: 0, wifiOnly: false),
      network: () => network,
      runner: (run) async {
        await run.stage(DownloadStageGlitch.transferring);
        run.progress(0.5);
        final gate = gates[run.job.id];
        if (gate == null) return;
        final remove = run.onCancel(() {
          if (!gate.isCompleted) {
            gate.completeError(const DownloadCancelledGlitch());
          }
        });
        await gate.future;
        remove();
      },
    );
    final service = DownloadServiceGlitch(
      supported: true,
      send: (method, data) async => calls.add((method, data)),
      title: (id) => (series: 'Series', chapter: 'Chapter $id'),
    )..attach(running, onStop: () => stops++);
    running.onCompleted = service.completed;
    return (running, service);
  }

  setUp(() {
    calls = [];
    gates = {};
    network = (online: true, unmetered: true);
    stops = 0;
  });

  tearDown(() async {
    await engine?.close();
    engine = null;
  });

  test(
    'the service stays up across chapters and stops with the queue',
    () async {
      await add(1);
      await add(2);
      gates[1] = Completer();
      gates[2] = Completer();
      final (running, service) = build();
      await running.start();
      await untilGlitch(() => running.activity.value[1]?.fraction == 0.5);
      await service.flush();
      expect(calls.single.$1, 'update');
      expect(calls.single.$2!['chapter'], 'Chapter 1');
      expect(calls.single.$2!['total'], 2);
      expect(calls.single.$2!['percent'], 50);
      gates[1]!.complete();
      await untilGlitch(() => running.activity.value[2]?.fraction == 0.5);
      await service.flush();
      expect(calls.map((call) => call.$1), everyElement('update'));
      expect(calls.last.$2!['chapter'], 'Chapter 2');
      expect(calls.last.$2!['completed'], 1);
      expect(calls.last.$2!['current'], 2);
      gates[2]!.complete();
      await running.idle();
      await service.flush();
      expect(calls.last.$1, 'stop');
      expect(service.running.value, false);
    },
  );

  test('a queue that only waits for the network holds no service', () async {
    await add(1);
    network = (online: false, unmetered: false);
    final (running, service) = build();
    await running.start();
    await running.idle();
    await service.flush();
    expect(calls, isEmpty);
    network = (online: true, unmetered: true);
    gates[1] = Completer();
    running.wake();
    await untilGlitch(() => running.activity.value[1]?.fraction == 0.5);
    await service.flush();
    expect(calls.single.$1, 'update');
    gates[1]!.complete();
    await running.idle();
  });

  test(
    'the stop action reaches the app and a timeout holds the queue',
    () async {
      await add(1);
      gates[1] = Completer();
      final (running, service) = build();
      await running.start();
      await untilGlitch(() => running.activity.value[1]?.fraction == 0.5);
      await service.flush();
      await native('stop');
      expect(stops, 1);
      await native('timeout');
      await running.idle();
      await service.flush();
      expect(running.held, true);
      expect(calls.last.$1, 'stop');
      expect(
        DownloadStageGlitch.of(downloadRepository.getById(1)!),
        DownloadStageGlitch.queued,
      );
      gates.remove(1);
      running.release();
      await running.idle();
      expect(
        DownloadStageGlitch.of(downloadRepository.getById(1)!),
        DownloadStageGlitch.complete,
      );
    },
  );

  test('a refused start is retried when the app returns', () async {
    await add(1);
    gates[1] = Completer();
    final running = engine = DownloadEngineGlitch(
      limits: () => (concurrent: 1, delaySeconds: 0, wifiOnly: false),
      network: () => network,
      runner: (run) => gates[1]!.future,
    );
    var refuse = true;
    final service = DownloadServiceGlitch(
      supported: true,
      send: (method, data) async {
        if (refuse) throw PlatformException(code: 'service_unavailable');
        calls.add((method, data));
      },
      title: (id) => (series: 'S', chapter: 'C'),
    )..attach(running, onStop: () {});
    await running.start();
    await untilGlitch(() => running.activeCount == 1);
    await service.flush();
    expect(service.running.value, false);
    expect(running.activeCount, 1);
    refuse = false;
    service.didChangeAppLifecycleState(AppLifecycleState.resumed);
    await service.flush();
    expect(calls, isNotEmpty);
    expect(calls.map((call) => call.$1), everyElement('update'));
    gates[1]!.complete();
    await running.idle();
  });

  test('releasing the engine ends the isolates it started', () async {
    build();
    final exited = ReceivePort();
    final worker = engineWorkerGlitch(await Isolate.spawn(_idle, null));
    worker.addOnExitListener(exited.sendPort);
    await native('release');
    await exited.first.timeout(const Duration(seconds: 5));
  });
}
