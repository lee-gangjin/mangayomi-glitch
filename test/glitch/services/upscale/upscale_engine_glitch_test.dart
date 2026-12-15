import 'package:mangayomi/glitch/services/upscale/janai_auto_glitch.dart';
import 'package:mangayomi/glitch/services/upscale/remote_upscale_server_limit_glitch.dart';

import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/glitch/modules/manga/reader/remote_upscale_glitch.dart';

import 'fake_assistant_token_glitch.dart';

import 'package:mangayomi/glitch/services/upscale/remote_upscale_budget_glitch.dart';
import 'package:mangayomi/glitch/providers/neural_engine_glitch.dart';
import 'package:mangayomi/glitch/services/upscale/upscale_engine_glitch.dart';
import 'package:mangayomi/glitch/modules/manga/reader/upscale_prefetch_glitch.dart';
import 'package:mangayomi/glitch/modules/manga/reader/upscale_glitch.dart';
import 'package:mangayomi/glitch/modules/manga/reader/upscale_limit_glitch.dart';
import 'package:mangayomi/glitch/modules/manga/reader/upscale_status_glitch.dart';
import 'package:mangayomi/services/reader/u_chap_data_preload.dart';

int _copy((String, String, int, int, String) request) {
  File(request.$1).copySync(request.$2);
  return 1;
}

int _heldCopy((String, String, int, int, String) request) {
  if (File('${request.$1}.hold').existsSync()) {
    File('${request.$1}.started').writeAsStringSync('started');
    final deadline = DateTime.now().add(const Duration(seconds: 5));
    while (!File('${request.$1}.released').existsSync()) {
      if (DateTime.now().isAfter(deadline)) return -1;
      sleep(const Duration(milliseconds: 2));
    }
  }
  return _copy(request);
}

int _limit((String, String, int, int, String) request) {
  final count = File('${request.$1}.calls');
  count.writeAsStringSync('x', mode: FileMode.append);
  return -2;
}

int _cancel() => 1;

Future<int> _remoteCopy(
  RemoteUpscaleRequestGlitch request,
  Future<void> cancelled,
) async {
  File('${request.$1}.remote').writeAsStringSync('${request.$5}|${request.$6}');
  File(request.$1).copySync(request.$2);
  return 1;
}

Future<int> _remoteDown(
  RemoteUpscaleRequestGlitch request,
  Future<void> cancelled,
) async => remoteUpscaleFailedGlitch;

Future<int> _remoteUpgrade(
  RemoteUpscaleRequestGlitch request,
  Future<void> cancelled,
) async {
  final marker = File('${request.$1}.attempted');
  if (!marker.existsSync()) {
    marker.writeAsStringSync('old server');
    return -3;
  }
  return _remoteMode(request, cancelled);
}

Future<int> _remoteMode(
  RemoteUpscaleRequestGlitch request,
  Future<void> cancelled,
) async {
  File('${request.$1}.mode').writeAsStringSync('${request.$4}');
  File(request.$1).copySync(
    isJaNaiModeGlitch(request.$4)
        ? janaiOutputPathGlitch(request.$2, 'mangajanai-1200p')
        : request.$2,
  );
  return 1;
}

Future<int> _remoteSlow(
  RemoteUpscaleRequestGlitch request,
  Future<void> cancelled,
) async {
  final dir = File(request.$1).parent;
  final marker = File('${dir.path}/${request.$2.split('/').last}.running');
  marker.writeAsStringSync('x');
  var stop = false;
  unawaited(cancelled.then((_) => stop = true));
  await Future<void>.delayed(const Duration(milliseconds: 300));
  if (stop) {
    marker.deleteSync();
    return 0;
  }
  final running = dir
      .listSync()
      .where((e) => e.path.endsWith('.running'))
      .length;
  final peak = File('${dir.path}/peak');
  final before = peak.existsSync() ? int.parse(peak.readAsStringSync()) : 0;
  if (running > before) peak.writeAsStringSync('$running');
  marker.deleteSync();
  File('${request.$2}.calls').writeAsStringSync('x', mode: FileMode.append);
  File(request.$1).copySync(request.$2);
  return 1;
}

Future<int> _remoteOrderedHeld(
  RemoteUpscaleRequestGlitch request,
  Future<void> cancelled,
) async {
  File('${File(request.$1).parent.path}/order').writeAsStringSync(
    '${File(request.$1).uri.pathSegments.last}\n',
    mode: FileMode.append,
  );
  return _remoteHeld(request, cancelled);
}

Future<int> _remoteHeld(
  RemoteUpscaleRequestGlitch request,
  Future<void> cancelled,
) async {
  File('${request.$1}.started').writeAsStringSync('started');
  var stop = false;
  unawaited(cancelled.then((_) => stop = true));
  final deadline = DateTime.now().add(const Duration(seconds: 60));
  while (!File('${request.$1}.released').existsSync()) {
    if (stop) return 0;
    if (DateTime.now().isAfter(deadline)) return remoteUpscaleFailedGlitch;
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
  File(request.$1).copySync(request.$2);
  return 1;
}

int _neverLocal((String, String, int, int, String) request) {
  File('${request.$1}.local').writeAsStringSync('used');
  return _copy(request);
}

Future<int> _remoteHeldUntilFinished(
  RemoteUpscaleRequestGlitch request,
  Future<void> cancelled,
) async {
  try {
    return await _remoteHeld(request, cancelled);
  } finally {
    File('${request.$1}.finished').writeAsStringSync('finished');
  }
}

int _pausable((String, String, int, int, String) request) {
  File('${request.$1}.started').writeAsStringSync('started');
  final tiles = DateTime.now().add(const Duration(milliseconds: 200));
  final deadline = DateTime.now().add(const Duration(seconds: 5));
  while (true) {
    if (File('${request.$1}.cancel').existsSync()) {
      File('${request.$1}.stopped').writeAsStringSync('stopped');
      return 0;
    }
    final pause = File('${request.$1}.pause');
    final paused = pause.existsSync() && pause.readAsStringSync() == 'true';
    if (!paused && DateTime.now().isAfter(tiles)) break;
    if (DateTime.now().isAfter(deadline)) return -1;
    sleep(const Duration(milliseconds: 2));
  }
  File('${request.$1}.finished').writeAsStringSync('finished');
  return _copy(request);
}

Future<void> _untilFile(String path) async {
  final deadline = DateTime.now().add(const Duration(seconds: 20));
  while (!File(path).existsSync()) {
    if (DateTime.now().isAfter(deadline)) fail('Worker timed out: $path');
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
}

Future<List<int>> _untilStarted(List<File> sources, int count) async {
  final deadline = DateTime.now().add(const Duration(seconds: 20));
  while (true) {
    final started = [
      for (var i = 0; i < sources.length; i++)
        if (File('${sources[i].path}.started').existsSync()) i,
    ];
    if (started.length >= count) return started;
    if (DateTime.now().isAfter(deadline)) {
      fail('Only $started started; expected $count');
    }
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
}

void main() {
  fakeAssistantTokenGlitch();
  setUpAll(() => NeuralEngineGlitch.platform = false);
  tearDownAll(
    () => NeuralEngineGlitch.platform = Platform.isIOS || Platform.isMacOS,
  );
  for (final jump in [false, true]) {
    test(jump ? 'new visible page bypasses old background preparation' : 'slow current-page preparation cannot be overtaken and inference stays parallel', () async {
      final dir = Directory.systemTemp.createTempSync('ordered-remote');
      addTearDown(() => dir.deleteSync(recursive: true));
      final preparing = Completer<void>();
      final release = Completer<void>();
      var preparations = 0;
      const config = RemoteUpscaleConfigGlitch(
        enabled: true,
        url: 'http://server',
        concurrency: 3,
      );
      final engine = UpscaleEngineGlitch(
        modelDirectory: (_) async => "test-models",
        directory: () async {
          if (++preparations == 1) {
            preparing.complete();
            await release.future;
          }
          return dir;
        },
        remoteConfig: () async => config,
        remoteSnapshot: () => config,
        remoteActive: () => true,
        remoteConcurrency: () => 3,
        serverLimit: RemoteUpscaleServerLimitGlitch(fetch: (_, _) async => 3),
        remoteProcess: _remoteOrderedHeld,
        cancelNative: _cancel,
        pauseNative: (_) {},
      );
      final sources = List.generate(
        jump ? 4 : 3,
        (i) => File('${dir.path}/$i')..writeAsBytesSync([i]),
      );
      final jobs = List.generate(3, (_) => UpscaleJobGlitch(background: true));
      final results = [
        for (var i = 0; i < 3; i++) engine.run(jobs[i], sources[i].path, 1),
      ];
      try {
        await preparing.future;
        await pumpEventQueue();
        expect(preparations, 1);
        expect(File('${dir.path}/order').existsSync(), isFalse);
        if (jump) {
          final queued = Completer<void>();
          final visible = UpscaleJobGlitch(
            onStage: (stage) {
              if (stage == UpscaleStageGlitch.waiting && !queued.isCompleted) {
                queued.complete();
              }
            },
          );
          jobs.add(visible);
          results.add(engine.run(visible, sources[3].path, 1));
          await queued.future;
        }
        release.complete();
        await _untilStarted(sources, 3);
        expect(
          File('${dir.path}/order').readAsLinesSync(),
          jump ? ['3', '1', '2'] : ['0', '1', '2'],
        );
        for (final source in sources) {
          File('${source.path}.released').writeAsStringSync('release');
        }
        final completed = await Future.wait(results);
        if (jump) expect(completed.first, isNull);
        expect(jump ? completed.skip(1) : completed, everyElement(isNotNull));
      } finally {
        if (!release.isCompleted) release.complete();
        for (final job in jobs) {
          engine.cancel(job);
        }
        await Future.wait(results);
      }
    });
  }

  test(
    'reader pause holds local work while remote work keeps flowing',
    () async {
      final dir = Directory.systemTemp.createTempSync(
        'upscale-remote-unpaused',
      );
      addTearDown(() => dir.deleteSync(recursive: true));
      final local = File('${dir.path}/local')..writeAsBytesSync([1, 2, 3]);
      final remote = File('${dir.path}/remote')..writeAsBytesSync([4, 5, 6]);
      const config = RemoteUpscaleConfigGlitch(
        enabled: true,
        url: 'https://example.test',
        concurrency: 2,
      );
      final engine = UpscaleEngineGlitch(
        modelDirectory: (_) async => "test-models",
        directory: () async => dir,
        serverLimit: RemoteUpscaleServerLimitGlitch(fetch: (_, _) async => 2),
        remoteConfig: () async => config,
        remoteSnapshot: () => config,
        remoteActive: () => true,
        remoteConcurrency: () => 2,
        process: _copy,
        remoteProcess: _remoteCopy,
        cancelNative: _cancel,
        pauseNative: (_) {},
      );
      await engine.prepareRemote();
      final owner = Object();
      engine.setPaused(owner, true);
      var localDone = false;
      final localRun = engine.run(UpscaleJobGlitch(), local.path, 8)
        ..whenComplete(() => localDone = true);
      final remoteRun = engine.run(UpscaleJobGlitch(), remote.path, 1);
      expect(await remoteRun.timeout(const Duration(seconds: 5)), isNotNull);
      expect(File('${remote.path}.remote').existsSync(), isTrue);
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(localDone, isFalse);
      engine.setPaused(owner, false);
      expect(await localRun.timeout(const Duration(seconds: 5)), isNotNull);
    },
  );

  test('remote jobs cannot interrupt concurrent local JaNai SPAN', () async {
    final dir = Directory.systemTemp.createTempSync('span-remote-isolation');
    addTearDown(() => dir.deleteSync(recursive: true));
    final local = File('${dir.path}/local')..writeAsBytesSync([1, 2, 3]);
    final remote = File('${dir.path}/remote')..writeAsBytesSync([4, 5, 6]);
    File('${local.path}.hold').writeAsStringSync('');
    var generations = 0;
    const config = RemoteUpscaleConfigGlitch(
      enabled: true,
      url: 'https://example.test',
      concurrency: 2,
    );
    final engine = UpscaleEngineGlitch(
      modelDirectory: (_) async => "test-models",
      directory: () async => dir,
      serverLimit: RemoteUpscaleServerLimitGlitch(fetch: (_, _) async => 2),
      remoteConfig: () async => config,
      remoteSnapshot: () => config,
      remoteActive: () => true,
      remoteConcurrency: () => 2,
      process: _heldCopy,
      remoteProcess: _remoteHeld,
      cancelNative: () => ++generations,
    );
    await engine.prepareRemote();
    expect(engine.concurrencyFor(8), 1);
    final localRun = engine.run(UpscaleJobGlitch(), local.path, 8);
    await _untilFile('${local.path}.started');
    final remoteJob = UpscaleJobGlitch();
    final remoteRun = engine.run(remoteJob, remote.path, 1);
    await _untilFile('${remote.path}.started');
    expect(generations, 1);
    engine.cancel(remoteJob);
    expect(await remoteRun, null);
    expect(generations, 1);
    File('${local.path}.released').writeAsStringSync('');
    expect(await localRun, isNotNull);
  });

  test(
    'memory wait remains waiting; a reader pause does not hold remote work',
    () async {
      final dir = Directory.systemTemp.createTempSync('upscale-budget-pause');
      addTearDown(() => dir.deleteSync(recursive: true));
      final source = File('${dir.path}/page')..writeAsBytesSync([1, 2, 3]);
      final release = Completer<int>();
      final never = Completer<void>();
      final held = RemoteUpscaleBudgetGlitch.shared.run(
        bytes: RemoteUpscaleBudgetGlitch.shared.capacity,
        cancelled: never.future,
        isCancelled: () => false,
        action: () => release.future,
      );
      final configured = Completer<void>();
      final stages = <UpscaleStageGlitch>[];
      final engine = UpscaleEngineGlitch(
        modelDirectory: (_) async => "test-models",
        serverLimit: RemoteUpscaleServerLimitGlitch(fetch: (_, _) async => 10),
        directory: () async => dir,
        remoteProcess: _remoteCopy,
        remoteConfig: () async {
          if (!configured.isCompleted) configured.complete();
          return const RemoteUpscaleConfigGlitch(
            enabled: true,
            url: 'http://server',
          );
        },
        remoteActive: () => true,
        cancelNative: _cancel,
        pauseNative: (_) {},
      );
      final owner = Object();
      final job = UpscaleJobGlitch(onStage: stages.add);
      final result = engine.run(job, source.path, 3);
      try {
        await configured.future;
        await Future<void>.delayed(const Duration(milliseconds: 30));
        expect(stages, isNot(contains(UpscaleStageGlitch.processing)));
        engine.setPaused(owner, true);
        release.complete(1);
        await held;
        expect(await result.timeout(const Duration(seconds: 5)), isNotNull);
        expect(File('${source.path}.remote').existsSync(), true);
        expect(stages, contains(UpscaleStageGlitch.processing));
        engine.setPaused(owner, false);
      } finally {
        if (!release.isCompleted) release.complete(1);
        engine.setPaused(owner, false);
        engine.cancel(job);
        await held;
        await result;
      }
    },
  );

  test(
    'remote cache follows server, encoding and pixel limit across restarts',
    () async {
      final dir = Directory.systemTemp.createTempSync('upscale-config');
      addTearDown(() => dir.deleteSync(recursive: true));
      final beforeLimit = UpscaleLimitGlitch.current;
      addTearDown(() => UpscaleLimitGlitch.current = beforeLimit);
      final source = File('${dir.path}/source')..writeAsBytesSync([1, 2, 3]);
      var config = const RemoteUpscaleConfigGlitch(
        enabled: true,
        url: 'http://server-a',
      );
      UpscaleEngineGlitch create() => UpscaleEngineGlitch(
        modelDirectory: (_) async => "test-models",
        serverLimit: RemoteUpscaleServerLimitGlitch(fetch: (_, _) async => 10),
        directory: () async => dir,
        remoteProcess: _remoteCopy,
        remoteConfig: () async => config,
        remoteSnapshot: () => config,
        remoteActive: () => true,
        cancelNative: _cancel,
        pauseNative: (_) {},
      );
      final engine = create();
      final first = await engine.run(UpscaleJobGlitch(), source.path, 3);
      expect(engine.isReadySync(source.path, 3), true);
      config = config.copyWith(url: 'http://server-b');
      expect(engine.isReadySync(source.path, 3), false);
      final second = await engine.run(UpscaleJobGlitch(), source.path, 3);
      expect(first, isNot(second));
      expect(
        File('${source.path}.remote').readAsStringSync(),
        'http://server-b|',
      );
      config = config.copyWith(format: 'png');
      final third = await create().run(UpscaleJobGlitch(), source.path, 3);
      expect(third, isNot(second));
      UpscaleLimitGlitch.current = beforeLimit + 1;
      final fourth = await engine.run(UpscaleJobGlitch(), source.path, 3);
      expect(fourth, isNot(third));
      expect(await create().run(UpscaleJobGlitch(), source.path, 3), fourth);
    },
  );

  test('canceling a stalled remote worker frees its slot', () async {
    final dir = Directory.systemTemp.createTempSync('upscale-cancel-remote');
    addTearDown(() => dir.deleteSync(recursive: true));
    final source = File('${dir.path}/source')..writeAsBytesSync([1, 2, 3]);
    final next = File('${dir.path}/next')..writeAsBytesSync([4, 5, 6]);
    final engine = UpscaleEngineGlitch(
      modelDirectory: (_) async => "test-models",
      serverLimit: RemoteUpscaleServerLimitGlitch(fetch: (_, _) async => 10),
      directory: () async => dir,
      remoteProcess: _remoteStalled,
      remoteConfig: () async =>
          const RemoteUpscaleConfigGlitch(enabled: true, url: 'http://server'),
      remoteActive: () => true,
      cancelNative: _cancel,
      pauseNative: (_) {},
    );
    final job = UpscaleJobGlitch();
    final result = engine.run(job, source.path, 3);
    for (var i = 0; !File('${source.path}.started').existsSync(); i++) {
      if (i == 200) fail('remote worker did not start');
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    engine.cancel(job);
    expect(await result.timeout(const Duration(seconds: 2)), isNull);
    expect(
      await engine
          .run(UpscaleJobGlitch(), next.path, 3)
          .timeout(const Duration(seconds: 2)),
      isNotNull,
    );
  });

  test(
    'visible pages bypass queued background work after interaction',
    () async {
      final directory = Directory.systemTemp.createTempSync('upscale-priority');
      addTearDown(() => directory.deleteSync(recursive: true));
      final engine = UpscaleEngineGlitch(
        modelDirectory: (_) async => "test-models",
        serverLimit: RemoteUpscaleServerLimitGlitch(fetch: (_, _) async => 10),
        directory: () async => directory,
        process: _copy,
        cancelNative: _cancel,
        pauseNative: (_) {},
      );
      final owner = Object();
      engine.setPaused(owner, true);
      final order = <int>[];
      final queued = List.generate(3, (_) => Completer<void>());
      final jobs = List.generate(
        3,
        (i) => UpscaleJobGlitch(
          background: i < 2,
          onStage: (stage) {
            if (stage == UpscaleStageGlitch.waiting && !queued[i].isCompleted) {
              queued[i].complete();
            }
            if (stage == UpscaleStageGlitch.processing) order.add(i);
          },
        ),
      );
      final pending = <Future<String?>>[];
      for (var i = 0; i < jobs.length; i++) {
        final source = File('${directory.path}/$i.png')..writeAsBytesSync([i]);
        pending.add(engine.run(jobs[i], source.path, 2));
        await queued[i].future.timeout(const Duration(seconds: 5));
      }
      engine.setPaused(owner, false);
      expect(await Future.wait(pending), everyElement(isNotNull));
      for (final job in jobs) {
        engine.cancel(job);
      }
      expect(order, [2, 0, 1]);
    },
  );

  test(
    'a touched source file (same content) keeps the finished result',
    () async {
      final directory = Directory.systemTemp.createTempSync('upscale-touch');
      addTearDown(() => directory.deleteSync(recursive: true));
      final engine = UpscaleEngineGlitch(
        modelDirectory: (_) async => "test-models",
        serverLimit: RemoteUpscaleServerLimitGlitch(fetch: (_, _) async => 10),
        directory: () async => directory,
        process: _heldCopy,
        cancelNative: _cancel,
        pauseNative: (_) {},
      );
      final source = File('${directory.path}/page.png')..writeAsBytesSync([7]);
      File('${source.path}.hold').writeAsStringSync('hold');
      final job = UpscaleJobGlitch();
      final running = engine.run(job, source.path, 2);
      await _untilFile('${source.path}.started');
      source.setLastModifiedSync(DateTime.now().add(const Duration(days: 1)));
      File('${source.path}.released').writeAsStringSync('released');
      expect(await running, isNotNull);
      expect(job.failure, isNull);
      engine.cancel(job);
      source.setLastModifiedSync(DateTime.now().add(const Duration(days: 2)));
      expect((await engine.cachedResult(source.path, 2))?.path, isNotNull);
      expect(engine.isReadySync(source.path, 2), isTrue);
      source.writeAsBytesSync([8]);
      source.setLastModifiedSync(DateTime.now().add(const Duration(days: 3)));
      expect(await engine.cachedResult(source.path, 2), isNull);
      expect(engine.isReadySync(source.path, 2), isFalse);
    },
  );

  test(
    'cancelled queued jobs finish while another inference is held',
    () async {
      final directory = Directory.systemTemp.createTempSync(
        'upscale-cancel-queue',
      );
      addTearDown(() => directory.deleteSync(recursive: true));
      final engine = UpscaleEngineGlitch(
        modelDirectory: (_) async => "test-models",
        serverLimit: RemoteUpscaleServerLimitGlitch(fetch: (_, _) async => 10),
        directory: () async => directory,
        process: _heldCopy,
        cancelNative: _cancel,
      );
      final source = File('${directory.path}/active.png')
        ..writeAsBytesSync([1]);
      File('${source.path}.hold').writeAsStringSync('hold');
      final active = UpscaleJobGlitch();
      final running = engine.run(active, source.path, 2);
      await _untilFile('${source.path}.started');
      final waiting = Completer<void>();
      final queued = UpscaleJobGlitch(
        onStage: (stage) {
          if (stage == UpscaleStageGlitch.waiting && !waiting.isCompleted) {
            waiting.complete();
          }
        },
      );
      final pending = engine.run(queued, source.path, 1);
      await waiting.future.timeout(const Duration(seconds: 5));
      engine.cancel(queued);
      try {
        expect(
          await pending.timeout(const Duration(milliseconds: 300)),
          isNull,
        );
      } finally {
        File('${source.path}.released').writeAsStringSync('released');
        await running;
        engine.cancel(active);
      }
    },
  );

  test(
    'visible callers share active prefetch before other foreground pages',
    () async {
      final directory = Directory.systemTemp.createTempSync('upscale-shared');
      addTearDown(() => directory.deleteSync(recursive: true));
      final order = <String>[];
      var cancels = 0;
      final engine = UpscaleEngineGlitch(
        modelDirectory: (_) async => "test-models",
        serverLimit: RemoteUpscaleServerLimitGlitch(fetch: (_, _) async => 10),
        directory: () async => directory,
        process: _heldCopy,
        cancelNative: () => ++cancels,
      );
      final source = File('${directory.path}/active.png')
        ..writeAsBytesSync([1]);
      final other = File('${directory.path}/other.png')..writeAsBytesSync([2]);
      File('${source.path}.hold').writeAsStringSync('hold');
      final background = UpscaleJobGlitch(
        background: true,
        onStage: (stage) {
          if (stage == UpscaleStageGlitch.processing) order.add('background');
        },
      );
      final running = engine.run(background, source.path, 2);
      await _untilFile('${source.path}.started');
      final joined = Completer<void>();
      final visible = UpscaleJobGlitch(
        onStage: (stage) {
          if (stage == UpscaleStageGlitch.waiting && !joined.isCompleted) {
            joined.complete();
          }
          if (stage == UpscaleStageGlitch.processing) order.add('duplicate');
        },
      );
      final shared = engine.run(visible, source.path, 2);
      await joined.future.timeout(const Duration(seconds: 5));
      final queued = Completer<void>();
      final next = UpscaleJobGlitch(
        onStage: (stage) {
          if (stage == UpscaleStageGlitch.waiting && !queued.isCompleted) {
            queued.complete();
          }
          if (stage == UpscaleStageGlitch.processing) order.add('next');
        },
      );
      final following = engine.run(next, other.path, 2);
      await queued.future.timeout(const Duration(seconds: 5));
      expect(background.cancelled, isFalse);
      expect(cancels, 1);
      File('${source.path}.released').writeAsStringSync('released');
      expect(await shared, await running);
      expect(await following, isNotNull);
      expect(order, ['background', 'duplicate', 'next']);
      for (final job in [background, visible, next]) {
        engine.cancel(job);
      }
    },
  );

  test(
    'different mode on the same source preempts background inference',
    () async {
      final directory = Directory.systemTemp.createTempSync(
        'upscale-mode-priority',
      );
      addTearDown(() => directory.deleteSync(recursive: true));
      final source = File('${directory.path}/active.png')
        ..writeAsBytesSync([1]);
      File('${source.path}.hold').writeAsStringSync('hold');
      final engine = UpscaleEngineGlitch(
        modelDirectory: (_) async => "test-models",
        serverLimit: RemoteUpscaleServerLimitGlitch(fetch: (_, _) async => 10),
        directory: () async => directory,
        process: _heldCopy,
        cancelNative: _cancel,
      );
      final background = UpscaleJobGlitch(background: true);
      final running = engine.run(background, source.path, 1);
      await _untilFile('${source.path}.started');
      final waiting = Completer<void>();
      final visible = UpscaleJobGlitch(
        onStage: (stage) {
          if (stage == UpscaleStageGlitch.waiting && !waiting.isCompleted) {
            waiting.complete();
          }
        },
      );
      final changed = engine.run(visible, source.path, 2);
      await waiting.future.timeout(const Duration(seconds: 5));
      expect(background.cancelled, isTrue);
      File('${source.path}.released').writeAsStringSync('released');
      expect(await running, isNull);
      expect(await changed, contains('/2-'));
      engine.cancel(visible);
    },
  );

  for (final cancel in [false, true]) {
    test('replaced source cannot poison disk cache (cancel=$cancel)', () async {
      final directory = Directory.systemTemp.createTempSync(
        'upscale-source-race',
      );
      addTearDown(() => directory.deleteSync(recursive: true));
      final source = File('${directory.path}/source.png')
        ..writeAsBytesSync([1]);
      final oldHash = await upscaleSourceHashGlitch(source.path);
      File('${source.path}.hold').writeAsStringSync('hold');
      final engine = UpscaleEngineGlitch(
        modelDirectory: (_) async => "test-models",
        serverLimit: RemoteUpscaleServerLimitGlitch(fetch: (_, _) async => 10),
        directory: () async => directory,
        process: _heldCopy,
        cancelNative: _cancel,
      );
      final job = UpscaleJobGlitch();
      final running = engine.run(job, source.path, 2);
      await _untilFile('${source.path}.started');
      source.writeAsBytesSync([2, 3]);
      if (cancel) engine.cancel(job);
      File('${source.path}.released').writeAsStringSync('released');
      expect(await running, isNull);
      expect((await engine.cachedResult(source.path, 2))?.path, isNull);
      expect(
        Directory('${directory.path}/upscale_glitch_v1')
            .listSync()
            .where((f) => f.path.endsWith('-$oldHash.jpg')),
        isEmpty,
      );
      engine.cancel(job);
      final fresh = UpscaleJobGlitch();
      final output = await engine.run(fresh, source.path, 2);
      expect(await File(output!).readAsBytes(), [2, 3]);
      engine.cancel(fresh);
      source.writeAsBytesSync([1]);
      final restored = UpscaleJobGlitch();
      final original = await engine.run(restored, source.path, 2);
      expect(await File(original!).readAsBytes(), [1]);
      engine.cancel(restored);
    });
  }

  test(
    'queue retains page status across turns and accepts active completion',
    () async {
      final directory = Directory.systemTemp.createTempSync('upscale-queue');
      addTearDown(() => directory.deleteSync(recursive: true));
      final engine = UpscaleEngineGlitch(
        modelDirectory: (_) async => "test-models",
        serverLimit: RemoteUpscaleServerLimitGlitch(fetch: (_, _) async => 10),
        directory: () async => directory,
        process: _heldCopy,
        cancelNative: _cancel,
      );
      final sources = List.generate(
        3,
        (i) => File('${directory.path}/$i.png')..writeAsBytesSync([i]),
      );
      for (final source in sources.take(2)) {
        final job = UpscaleJobGlitch();
        await engine.run(job, source.path, 2);
        engine.cancel(job);
      }
      File('${sources.last.path}.hold').writeAsStringSync('hold');
      final owner = Object();
      engine.setPaused(owner, true);
      final prefetch = UpscalePrefetchGlitch(engine: engine);
      final pages = List.generate(
        5,
        (i) => UChapDataPreload(null, null, null, false, null, i, null, i),
      );
      prefetch.prepareQueue(pages, 0, MangaUpscaleModeGlitch.anime4k);
      for (var i = 0; i < sources.length; i++) {
        prefetch.maybeAdd(
          index: i + 1,
          startIdx: 0,
          path: sources[i].path,
          mode: MangaUpscaleModeGlitch.anime4k,
        );
      }
      for (
        var i = 0;
        i < 100 &&
            upscaleQueueStatusGlitch.value
                    .where((s) => s == UpscaleStageGlitch.ready)
                    .length !=
                2;
        i++
      ) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      expect(upscaleQueueStatusGlitch.value, [
        UpscaleStageGlitch.ready,
        UpscaleStageGlitch.ready,
        UpscaleStageGlitch.waiting,
      ]);
      final active = prefetch.add(sources.last.path, 2);
      engine.setPaused(owner, false);
      await _untilFile('${sources.last.path}.started');
      final shifted = pages.skip(1).toList();
      prefetch.prepareQueue(shifted, 0, MangaUpscaleModeGlitch.anime4k);
      await Future<void>.delayed(Duration.zero);
      expect(upscaleQueueStatusGlitch.value, [
        UpscaleStageGlitch.ready,
        UpscaleStageGlitch.processing,
        UpscaleStageGlitch.waiting,
      ]);
      final updates = <List<UpscaleStageGlitch>>[];
      void record() => updates.add([...upscaleQueueStatusGlitch.value]);
      upscaleQueueStatusGlitch.addListener(record);
      addTearDown(() => upscaleQueueStatusGlitch.removeListener(record));
      prefetch.maybeAdd(
        index: 2,
        startIdx: 0,
        path: sources.last.path,
        mode: MangaUpscaleModeGlitch.anime4k,
      );
      expect(identical(prefetch.add(sources.last.path, 2), active), isTrue);
      engine.setPaused(owner, true);
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(
        updates.every((stages) => stages[1] == UpscaleStageGlitch.processing),
        isTrue,
      );
      engine.setPaused(owner, false);
      File('${sources.last.path}.released').writeAsStringSync('released');
      await active;
      upscaleQueueStatusGlitch.removeListener(record);
      await Future<void>.delayed(Duration.zero);
      expect(upscaleQueueStatusGlitch.value, [
        UpscaleStageGlitch.ready,
        UpscaleStageGlitch.ready,
        UpscaleStageGlitch.waiting,
      ]);
      prefetch.prepareQueue(shifted, 0, MangaUpscaleModeGlitch.waifu2x);
      await Future<void>.delayed(Duration.zero);
      expect(
        upscaleQueueStatusGlitch.value,
        List.filled(3, UpscaleStageGlitch.waiting),
      );
      prefetch.reset();
      await Future<void>.delayed(Duration.zero);
      expect(upscaleQueueStatusGlitch.value, isEmpty);
    },
  );

  test(
    'interaction gates prefetch, pauses and resumes without failure',
    () async {
      final directory = Directory.systemTemp.createTempSync(
        'upscale-interaction',
      );
      addTearDown(() => directory.deleteSync(recursive: true));
      final source = File('${directory.path}/page.png')..writeAsBytesSync([1]);
      var cancels = 0;
      final engine = UpscaleEngineGlitch(
        modelDirectory: (_) async => "test-models",
        serverLimit: RemoteUpscaleServerLimitGlitch(fetch: (_, _) async => 10),
        directory: () async => directory,
        process: _pausable,
        cancelNative: () {
          if (File('${source.path}.started').existsSync()) {
            cancels++;
            File('${source.path}.cancel').writeAsStringSync('cancel');
          }
          return 1;
        },
        pauseNative: (paused) =>
            File('${source.path}.pause').writeAsStringSync('$paused'),
      );
      final owner = Object();
      engine.setPaused(owner, true);
      final stages = <UpscaleStageGlitch>[];
      final job = UpscaleJobGlitch(background: true, onStage: stages.add);
      var completed = false;
      final result = engine.run(job, source.path, 3).then((value) {
        completed = true;
        return value;
      });
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(File('${source.path}.started').existsSync(), isFalse);
      engine.setPaused(owner, false);
      await _untilFile('${source.path}.started');
      engine.setPaused(owner, true);
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(File('${source.path}.pause').readAsStringSync(), 'true');
      expect(File('${source.path}.finished').existsSync(), isFalse);
      expect(File('${source.path}.stopped').existsSync(), isFalse);
      expect(cancels, 0);
      expect(completed, isFalse);
      expect(job.cancelled, isFalse);
      expect(job.failure, isNull);
      final abandoned = UpscaleJobGlitch();
      final cancelled = engine.run(abandoned, source.path, 2);
      engine.cancel(abandoned);
      expect(await cancelled, isNull);
      final other = Object();
      engine.setPaused(other, true);
      engine.setPaused(owner, false);
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(File('${source.path}.pause').readAsStringSync(), 'true');
      expect(completed, isFalse);
      engine.setPaused(other, false);
      expect(await result, isNotNull);
      expect(File('${source.path}.pause').readAsStringSync(), 'false');
      expect(File('${source.path}.finished').existsSync(), isTrue);
      expect(cancels, 0);
      expect(job.failure, isNull);
      expect(stages, [
        UpscaleStageGlitch.waiting,
        UpscaleStageGlitch.processing,
      ]);
      engine.cancel(job);
      File('${source.path}.started').deleteSync();
      File('${source.path}.finished').deleteSync();
      engine.setPaused(owner, true);
      final paused = UpscaleJobGlitch(background: true);
      final late = engine.run(paused, source.path, 2);
      engine.setPaused(owner, false);
      await _untilFile('${source.path}.started');
      engine.setPaused(owner, true);
      engine.cancel(paused);
      await _untilFile('${source.path}.stopped');
      engine.setPaused(owner, false);
      expect(await late, isNull);
      expect(paused.failure, isNull);
      expect(File('${source.path}.finished').existsSync(), isFalse);
    },
  );

  test(
    'prefetch limits survive job disposal and invalidate when source changes',
    () async {
      final directory = Directory.systemTemp.createTempSync('upscale-limit');
      addTearDown(() => directory.deleteSync(recursive: true));
      final source = File('${directory.path}/large.png')..writeAsBytesSync([1]);
      final engine = UpscaleEngineGlitch(
        modelDirectory: (_) async => "test-models",
        serverLimit: RemoteUpscaleServerLimitGlitch(fetch: (_, _) async => 10),
        directory: () async => directory,
        process: _limit,
        cancelNative: _cancel,
      );
      final prefetch = UpscalePrefetchGlitch(engine: engine);
      await prefetch.add(source.path, 2);
      expect(
        (await engine.cachedResult(source.path, 2))?.failure,
        'size_limit',
      );
      final job = UpscaleJobGlitch();
      expect(await engine.run(job, source.path, 2), isNull);
      expect(job.failure, 'size_limit');
      expect(File('${source.path}.calls').readAsStringSync(), 'x');
      expect((await engine.cachedResult(source.path, 1))?.failure, isNull);
      final limit = UpscaleLimitGlitch.current;
      addTearDown(() => UpscaleLimitGlitch.current = limit);
      UpscaleLimitGlitch.current = 4000000;
      expect(await engine.cachedResult(source.path, 2), isNull);
      await engine.run(UpscaleJobGlitch(), source.path, 2);
      source.writeAsBytesSync([1, 2]);
      expect((await engine.cachedResult(source.path, 2))?.failure, isNull);
      await engine.run(UpscaleJobGlitch(), source.path, 2);
      expect(File('${source.path}.calls').readAsStringSync(), 'xxx');
      engine.cancel(job);
      prefetch.reset();
    },
  );

  test(
    'prefetched pages are immediately reusable and stale work is cancelled',
    () async {
      final directory = Directory.systemTemp.createTempSync('upscale-prefetch');
      addTearDown(() => directory.deleteSync(recursive: true));
      final source = File('${directory.path}/next.png')
        ..writeAsBytesSync([4, 5, 6]);
      final engine = UpscaleEngineGlitch(
        modelDirectory: (_) async => "test-models",
        serverLimit: RemoteUpscaleServerLimitGlitch(fetch: (_, _) async => 10),
        directory: () async => directory,
        process: _copy,
        cancelNative: _cancel,
      );
      final prefetch = UpscalePrefetchGlitch(engine: engine);
      await prefetch.add(source.path, 2);
      final ready = (await engine.cachedResult(source.path, 2))?.path;
      expect(ready, isNotNull);
      final visible = UpscaleJobGlitch();
      final scrolling = Object();
      engine.setPaused(scrolling, true);
      try {
        expect(
          await engine
              .run(visible, source.path, 2)
              .timeout(const Duration(seconds: 1)),
          ready,
        );
      } finally {
        engine.setPaused(scrolling, false);
      }
      engine.cancel(visible);
      File(ready!).deleteSync();
      expect((await engine.cachedResult(source.path, 2))?.path, isNull);
      prefetch.reset();
      final stale = prefetch.add(source.path, 2);
      prefetch.reset();
      await stale;
      expect((await engine.cachedResult(source.path, 2))?.path, isNull);
      await prefetch.add(source.path, 2);
      expect((await engine.cachedResult(source.path, 2))?.path, isNotNull);
      source.writeAsBytesSync([1]);
      expect((await engine.cachedResult(source.path, 2))?.path, isNull);
      prefetch.reset();
    },
  );

  test(
    'queued workers do not capture engine Futures and cache by mode',
    () async {
      final directory = Directory.systemTemp.createTempSync('upscale-worker');
      addTearDown(() => directory.deleteSync(recursive: true));
      final source = File('${directory.path}/source.png')
        ..writeAsBytesSync([1, 2, 3]);
      final engine = UpscaleEngineGlitch(
        modelDirectory: (_) async => "test-models",
        serverLimit: RemoteUpscaleServerLimitGlitch(fetch: (_, _) async => 10),
        directory: () async => directory,
        process: _copy,
        cancelNative: _cancel,
      );
      final jobs = List.generate(3, (_) => UpscaleJobGlitch());
      final results = await Future.wait([
        engine.run(jobs[0], source.path, 1),
        engine.run(jobs[1], source.path, 2),
        engine.run(jobs[2], source.path, 3),
      ]);
      expect(results, everyElement(isNotNull));
      expect(results.toSet(), hasLength(3));
      expect(results[2], contains('3-se5-'));
      expect(await File(results[0]!).readAsBytes(), [1, 2, 3]);
      expect(jobs.map((j) => j.failure), everyElement(isNull));
      for (final job in jobs) {
        engine.cancel(job);
      }
      final cancelled = UpscaleJobGlitch();
      engine.cancel(cancelled);
      expect(await engine.run(cancelled, source.path, 1), isNull);
    },
  );

  test(
    'remote setting routes inference to the server and caches apart',
    () async {
      final directory = Directory.systemTemp.createTempSync('upscale-remote');
      addTearDown(() => directory.deleteSync(recursive: true));
      var config = const RemoteUpscaleConfigGlitch(
        enabled: true,
        url: 'http://10.0.0.5:8787',
        token: 'tk',
      );
      final engine = UpscaleEngineGlitch(
        modelDirectory: (_) async => "test-models",
        serverLimit: RemoteUpscaleServerLimitGlitch(fetch: (_, _) async => 10),
        directory: () async => directory,
        process: _neverLocal,
        cancelNative: _cancel,
        pauseNative: (_) {},
        remoteProcess: _remoteCopy,
        remoteConfig: () async => config,
        remoteSnapshot: () => config,
        remoteActive: () => config.active,
      );
      final source = File('${directory.path}/page.png')
        ..writeAsBytesSync([1, 2]);
      final remote = await engine.run(UpscaleJobGlitch(), source.path, 3);
      expect(remote, isNotNull);
      expect(remote!.split('/').last, startsWith('r3-'));
      expect(
        File('${source.path}.remote').readAsStringSync(),
        'http://10.0.0.5:8787|tk',
      );
      expect(File('${source.path}.local').existsSync(), false);
      config = config.copyWith(enabled: false);
      final local = await engine.run(UpscaleJobGlitch(), source.path, 3);
      expect(local!.split('/').last, startsWith('3-se5-'));
      expect(File('${source.path}.local').existsSync(), true);
      config = const RemoteUpscaleConfigGlitch(enabled: true, url: '');
      final noAddress = UpscaleJobGlitch();
      expect(await engine.run(noAddress, source.path, 2), isNotNull);
      expect(
        File('${source.path}.remote').readAsStringSync(),
        'http://10.0.0.5:8787|tk',
      );
    },
  );

  test(
    'the remote model option replaces the reader mode on the server',
    () async {
      final directory = Directory.systemTemp.createTempSync(
        'upscale-remote-model',
      );
      addTearDown(() => directory.deleteSync(recursive: true));
      const config = RemoteUpscaleConfigGlitch(
        enabled: true,
        url: 'http://10.0.0.5:8787',
        mode: 5,
      );
      final engine = UpscaleEngineGlitch(
        modelDirectory: (_) async => "test-models",
        serverLimit: RemoteUpscaleServerLimitGlitch(fetch: (_, _) async => 10),
        directory: () async => directory,
        process: _neverLocal,
        cancelNative: _cancel,
        pauseNative: (_) {},
        remoteProcess: _remoteMode,
        remoteConfig: () async => config,
        remoteSnapshot: () => config,
        remoteActive: () => config.active,
      );
      final source = File('${directory.path}/page.png')..writeAsBytesSync([6]);
      final result = await engine.run(UpscaleJobGlitch(), source.path, 3);
      expect(result!.split('/').last, startsWith('r5-'));
      expect(File('${source.path}.mode').readAsStringSync(), '5');
      expect(result, endsWith('-mangajanai-1200p.png'));
      final restarted = UpscaleEngineGlitch(
        modelDirectory: (_) async => "test-models",
        serverLimit: RemoteUpscaleServerLimitGlitch(fetch: (_, _) async => 10),
        directory: () async => directory,
        process: _neverLocal,
        cancelNative: _cancel,
        pauseNative: (_) {},
        remoteProcess: _remoteDown,
        remoteConfig: () async => config,
        remoteSnapshot: () => config,
        remoteActive: () => true,
      );
      expect(await restarted.run(UpscaleJobGlitch(), source.path, 3), result);

      expect((await engine.cachedResult(source.path, 3))?.path, result);
    },
  );

  test('JaNai retries after the server gains automatic mode support', () async {
    final directory = Directory.systemTemp.createTempSync(
      'upscale-janai-upgrade',
    );
    addTearDown(() => directory.deleteSync(recursive: true));
    const config = RemoteUpscaleConfigGlitch(
      enabled: true,
      url: 'http://10.0.0.5:8787',
      mode: 5,
    );
    final engine = UpscaleEngineGlitch(
      modelDirectory: (_) async => "test-models",
      serverLimit: RemoteUpscaleServerLimitGlitch(fetch: (_, _) async => 10),
      directory: () async => directory,
      process: _neverLocal,
      cancelNative: _cancel,
      pauseNative: (_) {},
      remoteProcess: _remoteUpgrade,
      remoteConfig: () async => config,
      remoteSnapshot: () => config,
      remoteActive: () => true,
    );
    final source = File('${directory.path}/page.png')..writeAsBytesSync([6]);
    final first = UpscaleJobGlitch();
    expect(await engine.run(first, source.path, 3), isNull);
    expect(first.failure, 'unsupported');
    expect(
      await engine.run(UpscaleJobGlitch(), source.path, 3),
      endsWith('-mangajanai-1200p.png'),
    );
    expect(File('${source.path}.local').existsSync(), isFalse);
  });

  test(
    'JaNai modes need the remote server and never run the native worker',
    () async {
      final directory = Directory.systemTemp.createTempSync(
        'upscale-remote-only',
      );
      addTearDown(() => directory.deleteSync(recursive: true));
      final engine = UpscaleEngineGlitch(
        modelDirectory: (_) async => "test-models",
        serverLimit: RemoteUpscaleServerLimitGlitch(fetch: (_, _) async => 10),
        directory: () async => directory,
        process: _neverLocal,
        cancelNative: _cancel,
        pauseNative: (_) {},
        remoteProcess: _remoteCopy,
        remoteConfig: () async => const RemoteUpscaleConfigGlitch(),
        remoteActive: () => false,
      );
      final source = File('${directory.path}/page.png')..writeAsBytesSync([4]);
      final job = UpscaleJobGlitch();
      expect(await engine.run(job, source.path, 5), isNull);
      expect(job.failure, 'remote_only');
      expect(File('${source.path}.local').existsSync(), false);
      expect(File('${source.path}.remote').existsSync(), false);
    },
  );

  test(
    'remote failure is reported without touching the local engine',
    () async {
      final directory = Directory.systemTemp.createTempSync(
        'upscale-remote-down',
      );
      addTearDown(() => directory.deleteSync(recursive: true));
      final engine = UpscaleEngineGlitch(
        modelDirectory: (_) async => "test-models",
        serverLimit: RemoteUpscaleServerLimitGlitch(fetch: (_, _) async => 10),
        directory: () async => directory,
        process: _neverLocal,
        cancelNative: _cancel,
        pauseNative: (_) {},
        remoteProcess: _remoteDown,
        remoteConfig: () async => const RemoteUpscaleConfigGlitch(
          enabled: true,
          url: 'http://10.0.0.5:8787',
        ),
        remoteActive: () => true,
      );
      final source = File('${directory.path}/page.png')..writeAsBytesSync([3]);
      final job = UpscaleJobGlitch();
      expect(await engine.run(job, source.path, 1), isNull);
      expect(job.failure, 'remote');
      expect(File('${source.path}.local').existsSync(), false);
    },
  );

  test('remote jobs overlap up to the configured concurrency', () async {
    Future<int> peakFor(
      int concurrency, {
      int serverCapacity = 10,
      bool titleOverride = false,
    }) async {
      final directory = Directory.systemTemp.createTempSync('upscale-conc');
      addTearDown(() => directory.deleteSync(recursive: true));
      final engine = UpscaleEngineGlitch(
        modelDirectory: (_) async => "test-models",
        serverLimit: RemoteUpscaleServerLimitGlitch(
          fetch: (_, _) async => serverCapacity,
        ),
        directory: () async => directory,
        process: _neverLocal,
        cancelNative: _cancel,
        pauseNative: (_) {},
        remoteProcess: _remoteSlow,
        remoteConfig: () async => RemoteUpscaleConfigGlitch(
          enabled: !titleOverride,
          mode: 3,
          url: 'http://10.0.0.5:8787',
          concurrency: concurrency,
        ),
        remoteActive: () => !titleOverride,
        remoteConcurrency: () => concurrency,
      );
      await engine.prepareRemote();
      expect(engine.concurrencyFor(-1), concurrency.clamp(1, serverCapacity));
      expect(engine.concurrencyFor(8), 1);
      if (titleOverride) expect(engine.concurrencyFor(3), 1);
      final runs = <Future<String?>>[];
      for (var i = 0; i < 4; i++) {
        final source = File('${directory.path}/page$i.png')
          ..writeAsBytesSync([i, 7]);
        runs.add(
          engine.run(
            UpscaleJobGlitch(background: true),
            source.path,
            titleOverride ? -1 : 3,
          ),
        );
      }
      expect((await Future.wait(runs)).whereType<String>().length, 4);
      return int.parse(File('${directory.path}/peak').readAsStringSync());
    }

    expect(await peakFor(3, titleOverride: true), 3);
    expect(await peakFor(4, serverCapacity: 2, titleOverride: true), 2);
    expect(await peakFor(1), 1);
    expect(await peakFor(2), 2);
    expect(await peakFor(4, serverCapacity: 2), 2);
    expect(await peakFor(2, serverCapacity: 1), 1);
  });

  test(
    'title remote prefetch refills slots with global remote disabled',
    () async {
      final directory = Directory.systemTemp.createTempSync(
        'upscale-prefetch-slots',
      );
      final engine = UpscaleEngineGlitch(
        modelDirectory: (_) async => "test-models",
        serverLimit: RemoteUpscaleServerLimitGlitch(fetch: (_, _) async => 10),
        directory: () async => directory,
        process: _neverLocal,
        cancelNative: _cancel,
        pauseNative: (_) {},
        remoteProcess: _remoteHeld,
        remoteConfig: () async => const RemoteUpscaleConfigGlitch(
          enabled: false,
          mode: 3,
          url: 'http://unused',
          concurrency: 2,
        ),
        remoteSnapshot: () => const RemoteUpscaleConfigGlitch(
          enabled: false,
          mode: 3,
          url: 'http://unused',
          concurrency: 2,
        ),
        remoteActive: () => false,
        remoteConcurrency: () => 2,
      );
      final queue = UpscalePrefetchGlitch(engine: engine);
      final sources = List.generate(
        5,
        (i) => File('${directory.path}/$i.png')..writeAsBytesSync([i, 7]),
      );
      final runs = [for (final source in sources) queue.add(source.path, -1)];
      void release(int i) =>
          File('${sources[i].path}.released').writeAsStringSync('go');
      try {
        final first = await _untilStarted(sources, 2);
        expect(first, hasLength(2));
        release(first[0]);
        await runs[first[0]];
        final second = await _untilStarted(sources, 3);
        expect(second, hasLength(3));
        expect(
          File('${sources[first[1]].path}.released').existsSync(),
          isFalse,
        );
        final next = second.singleWhere((i) => !first.contains(i));
        release(next);
        await runs[next];
        expect(await _untilStarted(sources, 4), hasLength(4));
      } finally {
        for (var i = 0; i < sources.length; i++) {
          release(i);
        }
        await Future.wait(runs);
        queue.reset();
        directory.deleteSync(recursive: true);
      }
    },
  );

  test(
    'page turns keep active remote prefetches and discard old queued pages',
    () async {
      final directory = Directory.systemTemp.createTempSync(
        'upscale-prefetch-turn',
      );
      final engine = UpscaleEngineGlitch(
        modelDirectory: (_) async => "test-models",
        serverLimit: RemoteUpscaleServerLimitGlitch(fetch: (_, _) async => 10),
        directory: () async => directory,
        process: _neverLocal,
        cancelNative: _cancel,
        pauseNative: (_) {},
        remoteProcess: _remoteHeldUntilFinished,
        remoteConfig: () async => const RemoteUpscaleConfigGlitch(
          enabled: true,
          url: 'http://unused',
          concurrency: 2,
        ),
        remoteSnapshot: () => const RemoteUpscaleConfigGlitch(
          enabled: true,
          url: 'http://unused',
          concurrency: 2,
        ),
        remoteActive: () => true,
        remoteConcurrency: () => 2,
      );
      final queue = UpscalePrefetchGlitch(engine: engine);
      final sources = List.generate(
        5,
        (i) => File('${directory.path}/$i.png')..writeAsBytesSync([i, 8]),
      );
      final runs = [
        for (final source in sources.take(4)) queue.add(source.path, 3),
      ];
      void release(int i) =>
          File('${sources[i].path}.released').writeAsStringSync('go');
      List<int> active = [];
      try {
        active = await _untilStarted(sources, 2);
        expect(active, hasLength(2));
        expect(
          identical(queue.add(sources[active[0]].path, 3), runs[active[0]]),
          isTrue,
        );
        queue.reset(cancelActive: false);
        expect(
          identical(queue.add(sources[active[0]].path, 3), runs[active[0]]),
          isTrue,
        );
        expect(
          identical(queue.add(sources[active[1]].path, 3), runs[active[1]]),
          isTrue,
        );
        runs.add(queue.add(sources[4].path, 3));
        release(active[0]);
        await runs[active[0]];
        await _untilFile('${sources[4].path}.started');
        expect(
          (await engine.cachedResult(sources[active[0]].path, 3))?.path,
          isNotNull,
        );
        for (var i = 0; i < 4; i++) {
          if (!active.contains(i)) {
            expect(File('${sources[i].path}.started').existsSync(), isFalse);
          }
        }
        queue.reset();
      } finally {
        for (var i = 0; i < sources.length; i++) {
          release(i);
        }
        await Future.wait(runs);
        if (active.length == 2) {
          expect(
            (await engine.cachedResult(sources[active[1]].path, 3))?.path,
            isNull,
          );
        }
        queue.reset();
        for (final source in sources) {
          if (File('${source.path}.started').existsSync()) {
            await _untilFile('${source.path}.finished');
          }
        }
        directory.deleteSync(recursive: true);
      }
    },
  );

  test('two requests for one page share a single remote run', () async {
    final directory = Directory.systemTemp.createTempSync('upscale-dup');
    addTearDown(() => directory.deleteSync(recursive: true));
    final engine = UpscaleEngineGlitch(
      modelDirectory: (_) async => "test-models",
      serverLimit: RemoteUpscaleServerLimitGlitch(fetch: (_, _) async => 10),
      directory: () async => directory,
      process: _neverLocal,
      cancelNative: _cancel,
      pauseNative: (_) {},
      remoteProcess: _remoteSlow,
      remoteConfig: () async => const RemoteUpscaleConfigGlitch(
        enabled: true,
        url: 'http://10.0.0.5:8787',
        concurrency: 2,
      ),
      remoteActive: () => true,
      remoteConcurrency: () => 2,
    );
    final source = File('${directory.path}/page.png')..writeAsBytesSync([9]);
    final results = await Future.wait([
      engine.run(UpscaleJobGlitch(background: true), source.path, 3),
      engine.run(UpscaleJobGlitch(), source.path, 3),
    ]);
    expect(results[0], isNotNull);
    expect(results[1], results[0]);
    expect(File('${results[0]!}.calls').readAsStringSync(), 'x');
  });
}

Future<int> _remoteStalled(
  RemoteUpscaleRequestGlitch request,
  Future<void> cancelled,
) async {
  if (request.$1.endsWith('/source')) {
    File('${request.$1}.started').writeAsStringSync('started');
    await Completer<void>().future;
  }
  return _remoteCopy(request, cancelled);
}
