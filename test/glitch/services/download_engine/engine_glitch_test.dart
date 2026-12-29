import 'dart:async';

import 'package:flutter/widgets.dart' show AppLifecycleState;
import 'package:mangayomi/glitch/modules/manga/download/providers/downloads_glitch.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/glitch/services/download_engine/engine_glitch.dart';
import 'package:mangayomi/glitch/models/download_job_glitch.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/repositories/download_repository.dart';
import 'package:mangayomi/services/download_manager/download_queue_order.dart';

import '../../repositories/download_queue_database_glitch.dart';
import 'wait_glitch.dart';

void main() {
  final database = DownloadQueueDatabaseGlitch();
  late DateTime clock;
  late DownloadNetworkGlitch network;
  late List<String> log;
  late Map<int, Completer<void>> gates;
  late Map<int, List<Object>> faults;
  DownloadEngineGlitch? engine;

  Future<void> add(
    int id, {
    int manga = 1,
    ItemType type = ItemType.manga,
  }) async {
    final isar = database.isar;
    isar.writeTxnSync(() {
      if (isar.mangas.getSync(manga) == null) {
        isar.mangas.putSync(
          Manga(
            id: manga,
            source: 'source$manga',
            author: '',
            artist: '',
            genre: const [],
            imageUrl: '',
            lang: 'en',
            link: '',
            name: 'n',
            status: Status.ongoing,
            description: '',
            sourceId: manga,
            itemType: type,
          ),
        );
      }
      final chapter = Chapter(id: id, mangaId: manga, name: 'c$id');
      isar.chapters.putSync(chapter);
      chapter.manga.value = isar.mangas.getSync(manga);
      chapter.manga.saveSync();
    });
    await downloadRepository.enqueue(database.isar.chapters.getSync(id)!);
  }

  DownloadEngineGlitch build({int concurrent = 2, bool wifiOnly = false}) =>
      engine = DownloadEngineGlitch(
        limits: () =>
            (concurrent: concurrent, delaySeconds: 0, wifiOnly: wifiOnly),
        network: () => network,
        now: () => clock,
        runner: (run) async {
          log.add('start ${run.job.id}');
          await run.stage(DownloadStageGlitch.transferring);
          final fault = faults[run.job.id];
          if (fault != null && fault.isNotEmpty) throw fault.removeAt(0);
          final gate = gates[run.job.id];
          if (gate != null) {
            final remove = run.onCancel(() {
              if (!gate.isCompleted) {
                gate.completeError(const DownloadCancelledGlitch());
              }
            });
            await gate.future;
            remove();
          }
          log.add('done ${run.job.id}');
        },
      );

  DownloadStageGlitch stage(int id) =>
      DownloadStageGlitch.of(downloadRepository.getById(id)!);

  setUp(() {
    clock = DateTime(2026, 11, 25, 12);
    network = (online: true, unmetered: true);
    log = [];
    gates = {};
    faults = {};
  });

  tearDown(() async {
    await engine?.close();
    engine = null;
  });

  test('one source runs serially and other sources fill the slots', () async {
    await add(1);
    await add(2);
    await add(3, manga: 2);
    gates[1] = Completer();
    gates[3] = Completer();
    final running = build();
    await running.start();
    await untilGlitch(() => running.activity.value.length == 2);
    expect(log, ['start 1', 'start 3']);
    expect(running.activity.value.keys, {1, 3});
    gates[1]!.complete();
    await untilGlitch(() => log.length == 5);
    expect(log, ['start 1', 'start 3', 'done 1', 'start 2', 'done 2']);
    gates[3]!.complete();
    await running.idle();
    expect([1, 2, 3].map(stage), everyElement(DownloadStageGlitch.complete));
  });

  test('a queued download whose chapter is gone never starts', () async {
    await add(1);
    await add(2);
    gates[1] = Completer();
    final running = build();
    await running.start();
    await untilGlitch(() => running.queue.value.pending.length == 2);
    database.isar.writeTxnSync(() => database.isar.chapters.deleteSync(2));
    gates[1]!.complete();
    await running.idle();
    expect(log, ['start 1', 'done 1']);
    expect(running.queue.value.pending, isEmpty);
  });

  test('queued downloads start in the order the queue screen lists, a '
      'manual order first', () async {
    for (final id in [110, 109, 108, 101]) {
      await add(id);
    }
    await DownloadQueueOrder.setOrder([109]);
    await build(concurrent: 1).start();
    await engine!.idle();
    expect(log.where((line) => line.startsWith('start')), [
      'start 109',
      'start 101',
      'start 108',
      'start 110',
    ]);
  });

  test('novels keep their source serial', () async {
    await add(1, type: ItemType.novel);
    await add(2, type: ItemType.novel);
    gates[1] = Completer();
    final running = build(concurrent: 2);
    await running.start();
    await untilGlitch(() => log.contains('start 1'));
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(log, ['start 1']);
    gates[1]!.complete();
    await running.idle();
    expect(log, ['start 1', 'done 1', 'start 2', 'done 2']);
    expect([1, 2].map(stage), everyElement(DownloadStageGlitch.complete));
  });

  test('a transient failure waits, retries and then gives up', () async {
    await add(1);
    faults[1] = List.generate(
      downloadMaxAttemptsGlitch,
      (_) => StateError('boom'),
    );
    final running = build();
    await running.start();
    await running.idle();
    var row = downloadRepository.getById(1)!;
    expect(stage(1), DownloadStageGlitch.waiting);
    expect(row.detail, startsWith('retry|'));
    expect(row.detail, contains('boom'));
    expect(row.attempts, 1);
    expect(
      row.retryAt,
      clock.add(downloadBackoffGlitch(1)).millisecondsSinceEpoch,
    );
    running.wake();
    await running.idle();
    expect(log, ['start 1']);
    for (var attempt = 2; attempt <= downloadMaxAttemptsGlitch; attempt++) {
      clock = clock.add(const Duration(minutes: 10));
      running.wake();
      await running.idle();
    }
    row = downloadRepository.getById(1)!;
    expect(stage(1), DownloadStageGlitch.failed);
    expect(row.detail, contains('boom'));
    expect(row.failed, 1);
    expect(log.length, downloadMaxAttemptsGlitch);
  });

  test('a retry that succeeds completes and clears the counters', () async {
    await add(1);
    faults[1] = [const DownloadRetryGlitch('expired', refresh: true)];
    final running = build();
    await running.start();
    await running.idle();
    await running.store.plan(1, downloadRepository.getById(1)!.generation, 'p');
    expect(downloadRepository.getById(1)!.attempts, 1);
    clock = clock.add(const Duration(minutes: 1));
    running.wake();
    await running.idle();
    final row = downloadRepository.getById(1)!;
    expect(stage(1), DownloadStageGlitch.complete);
    expect(row.attempts, 0);
    expect(row.transferPlan, null);
  });

  test('repeating partial progress cannot reset the failure budget', () async {
    await add(1, type: ItemType.anime);
    var calls = 0;
    final running = engine = DownloadEngineGlitch(
      limits: () => (concurrent: 1, delaySeconds: 0, wifiOnly: false),
      network: () => network,
      now: () => clock,
      runner: (run) async {
        calls++;
        await run.stage(DownloadStageGlitch.transferring);
        run.progress(0.1);
        run.progress(0.5);
        throw const DownloadRetryGlitch('Connection lost');
      },
    );
    await running.start();
    await running.idle();
    for (var i = 1; i <= downloadMaxAttemptsGlitch; i++) {
      clock = clock.add(const Duration(minutes: 10));
      running.wake();
      await running.idle();
    }
    expect(stage(1), DownloadStageGlitch.failed);
    expect(calls, downloadMaxAttemptsGlitch);
  });

  test('a refresh fault drops the stored plan', () async {
    await add(1);
    await const DownloadStoreGlitchProbe().seed(1, 'stale');
    faults[1] = [const DownloadRetryGlitch('expired', refresh: true)];
    final running = build();
    await running.start();
    await running.idle();
    expect(downloadRepository.getById(1)!.transferPlan, null);
  });

  test('offline waits without spending attempts and resumes online', () async {
    await add(1);
    network = (online: false, unmetered: false);
    final running = build();
    await running.start();
    await running.idle();
    expect(log, isEmpty);
    expect(downloadRepository.getById(1)!.detail, 'network');
    expect(downloadRepository.getById(1)!.attempts, 0);
    network = (online: true, unmetered: false);
    running.wake();
    await running.idle();
    expect(stage(1), DownloadStageGlitch.complete);
  });

  test('a failure while offline is a network wait, not an attempt', () async {
    await add(1);
    faults[1] = [StateError('socket')];
    final running = build();
    gates[1] = Completer()..complete();
    network = (online: true, unmetered: true);
    await running.start();
    network = (online: false, unmetered: false);
    await running.idle();
    expect(downloadRepository.getById(1)!.detail, 'network');
    expect(downloadRepository.getById(1)!.attempts, 0);
  });

  test('wifi only waits on a metered network', () async {
    await add(1);
    network = (online: true, unmetered: false);
    final running = build(wifiOnly: true);
    await running.start();
    await running.idle();
    expect(downloadRepository.getById(1)!.detail, 'wifi');
    network = (online: true, unmetered: true);
    running.wake();
    await running.idle();
    expect(stage(1), DownloadStageGlitch.complete);
  });

  test('a running wifi-only job stops when the network turns metered and '
      'runs again on wifi', () async {
    await add(1);
    gates[1] = Completer();
    final running = build(wifiOnly: true);
    await running.start();
    await untilGlitch(() => log.contains('start 1'));
    network = (online: true, unmetered: false);
    running.wake();
    await running.idle();
    expect(stage(1), DownloadStageGlitch.waiting);
    expect(downloadRepository.getById(1)!.detail, 'wifi');
    expect(log, ['start 1']);
    gates.remove(1);
    network = (online: true, unmetered: true);
    running.wake();
    await running.idle();
    expect(log, ['start 1', 'start 1', 'done 1']);
    expect(stage(1), DownloadStageGlitch.complete);
  });

  test('pause and resume preserve the backoff of waiting rows', () async {
    await add(1);
    await add(2);
    await add(3, manga: 2);
    gates[1] = Completer();
    final running = build(concurrent: 1);
    await running.store.wait(
      2,
      downloadRepository.getById(2)!.generation,
      DownloadWaitGlitch.retry,
      retryAt: clock.add(const Duration(minutes: 5)).millisecondsSinceEpoch,
    );
    await running.start();
    await untilGlitch(() => log.contains('start 1'));
    expect(running.queue.value.pending, {1, 2, 3});
    running.pause();
    await running.idle();
    gates.remove(1);
    running.resume();
    await running.idle();
    expect(running.queue.value.pending, {2});
  });

  test('pause stops a running job and resume runs it again', () async {
    await add(1);
    gates[1] = Completer();
    final running = build();
    await running.start();
    await untilGlitch(
      () =>
          running.activity.value[1]?.stage == DownloadStageGlitch.transferring,
    );
    running.pause();
    await running.idle();
    expect(stage(1), DownloadStageGlitch.queued);
    expect(log, ['start 1']);
    gates.remove(1);
    running.resume();
    await running.idle();
    expect(stage(1), DownloadStageGlitch.complete);
  });

  test('a cancelled job stops and is not written again', () async {
    await add(1);
    gates[1] = Completer();
    final running = build();
    await running.start();
    await untilGlitch(
      () =>
          running.activity.value[1]?.stage == DownloadStageGlitch.transferring,
    );
    await downloadRepository.deleteAll([1]);
    running.cancel(1);
    await running.idle();
    expect(downloadRepository.getById(1), null);
    expect(log, ['start 1']);
  });

  test('a restarted request outlives the attempt it replaced', () async {
    await add(1);
    gates[1] = Completer();
    final running = build();
    await running.start();
    await untilGlitch(
      () =>
          running.activity.value[1]?.stage == DownloadStageGlitch.transferring,
    );
    final chapter = database.isar.chapters.getSync(1)!;
    await downloadRepository.deleteAll([1]);
    await downloadRepository.enqueue(chapter);
    running.cancel(1);
    gates.remove(1);
    await running.idle();
    expect(stage(1), DownloadStageGlitch.complete);
    expect(log, ['start 1', 'start 1', 'done 1']);
  });

  test('a job left mid-transfer by a dead process starts again', () async {
    await add(1);
    await const DownloadStoreGlitchProbe().phase(1, 'transferring');
    final running = build();
    await running.start();
    await running.idle();
    expect(stage(1), DownloadStageGlitch.complete);
  });

  test(
    'iOS only holds hidden downloads and resumes once after cancellation',
    () async {
      await add(1);
      gates[1] = Completer();
      final running = build();
      void state(AppLifecycleState value, {bool ios = true}) =>
          downloadLifecycleGlitch(running, value, ios: ios);
      await running.start();
      await untilGlitch(
        () =>
            running.activity.value[1]?.stage ==
            DownloadStageGlitch.transferring,
      );
      state(AppLifecycleState.inactive);
      state(AppLifecycleState.paused, ios: false);
      expect(running.held, isFalse);
      expect(gates[1]!.isCompleted, isFalse);
      state(AppLifecycleState.hidden);
      state(AppLifecycleState.paused);
      await add(2, manga: 2);
      running.request(2);
      await running.settled(2);
      await running.idle();
      expect(stage(1), DownloadStageGlitch.queued);
      expect(log, ['start 1']);
      expect(downloadRepository.getById(1)!.attempts, 0);
      state(AppLifecycleState.inactive);
      expect(running.held, isTrue);
      gates.clear();
      state(AppLifecycleState.resumed);
      state(AppLifecycleState.resumed);
      await running.idle();
      expect(
        log.where((e) => e.startsWith('done')),
        unorderedEquals(['done 1', 'done 2']),
      );
    },
  );

  test(
    'a paused restart reclaims handed work without reviving manual stops',
    () async {
      for (var id = 1; id <= 4; id++) {
        await add(id);
      }
      const probe = DownloadStoreGlitchProbe();
      await probe.seed(1, 'saved plan');
      await probe.phase(1, 'handed');
      final running = build();
      final gen = downloadRepository.getById(1)!.generation;
      await running.store.progress(1, gen, 52);
      await running.store.pause([2]);
      await running.store.complete(
        3,
        downloadRepository.getById(3)!.generation,
      );
      await downloadRepository.save(
        downloadRepository.getById(4)!
          ..phase = 'waiting'
          ..detail = 'app',
      );
      await database.reopen();
      downloadLifecycleGlitch(running, AppLifecycleState.paused, ios: true);
      await running.start(paused: true);
      downloadLifecycleGlitch(running, AppLifecycleState.resumed, ios: true);
      await running.idle();
      expect(log, isEmpty);
      expect(running.paused, isTrue);
      expect(stage(4), DownloadStageGlitch.queued);
      final row = downloadRepository.getById(1)!;
      expect(
        [row.phase, row.transferPlan, row.generation, row.succeeded],
        ['queued', 'saved plan', gen, 52],
      );
      running.resume();
      await running.idle();
      expect(log, ['start 1', 'done 1', 'start 4', 'done 4']);
      expect(stage(2), DownloadStageGlitch.paused);
      expect(stage(3), DownloadStageGlitch.complete);
    },
  );

  test('closing an active queue settles and restarts from disk once', () async {
    await add(1);
    gates[1] = Completer();
    final running = build();
    await running.start();
    await untilGlitch(
      () =>
          running.activity.value[1]?.stage == DownloadStageGlitch.transferring,
    );
    await running.close().timeout(const Duration(seconds: 3));
    expect(stage(1), DownloadStageGlitch.queued);
    await database.reopen();
    gates.clear();
    final replacement = build();
    await replacement.start();
    await replacement.idle();
    expect(log, ['start 1', 'start 1', 'done 1']);
  });

  test('a user pause keeps the row out of the queue', () async {
    await add(1);
    gates[1] = Completer();
    final running = build();
    await running.start();
    await untilGlitch(
      () =>
          running.activity.value[1]?.stage == DownloadStageGlitch.transferring,
    );
    await running.store.pause([1]);
    running.cancel(1);
    await running.idle();
    expect(stage(1), DownloadStageGlitch.paused);
    running.wake();
    await running.idle();
    expect(log, ['start 1']);
  });
}

class DownloadStoreGlitchProbe {
  const DownloadStoreGlitchProbe();

  Future<void> seed(int id, String plan) async {
    final row = downloadRepository.getById(id)!..transferPlan = plan;
    await downloadRepository.save(row);
  }

  Future<void> phase(int id, String phase) async {
    final row = downloadRepository.getById(id)!..phase = phase;
    await downloadRepository.save(row);
  }
}
