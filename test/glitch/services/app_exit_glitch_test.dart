import 'dart:async';
import 'dart:io';

import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/glitch/services/app_exit_glitch.dart';
import 'package:mangayomi/repositories/db_write_queue.dart';
import 'package:mangayomi/utils/window_geometry.dart';

class _Seen with WidgetsBindingObserver {
  final states = <AppLifecycleState>[];

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) => states.add(state);
}

void _frame() {
  final binding = WidgetsBinding.instance;
  final draw = binding.platformDispatcher.onDrawFrame;
  if (draw != null) return draw();
  binding.handleBeginFrame(null);
  binding.handleDrawFrame();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final seen = _Seen();

  late Timer frames;
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const channel = MethodChannel('window_manager');

  setUp(() {
    WidgetsBinding.instance.platformDispatcher
      ..onBeginFrame = null
      ..onDrawFrame = null;
    messenger.setMockMethodCallHandler(channel, (_) async => true);
    WidgetsBinding.instance.addObserver(seen);
    seen.states.clear();
    frames = Timer.periodic(const Duration(milliseconds: 5), (_) {
      _frame();
    });
  });

  tearDown(() async {
    frames.cancel();
    AppExitGlitch.cancel();
    messenger.setMockMethodCallHandler(channel, null);
    await Future<void>.delayed(Duration.zero);
    WidgetsBinding.instance.removeObserver(seen);
  });

  test('prepare tells the app once and waits for the queued saves', () async {
    var saved = false;
    unawaited(
      dbWriteQueue.run(() async {
        await Future<void>.delayed(const Duration(milliseconds: 20));
        saved = true;
      }),
    );
    final first = AppExitGlitch.prepare();
    expect(identical(first, AppExitGlitch.prepare()), isTrue);

    expect(await first, AppExitStateGlitch.ready);
    expect(saved, isTrue);
    expect(
      seen.states.where((state) => state == AppLifecycleState.paused).length,
      1,
    );
  });

  test('a tracked save chain is waited for to its end, however late', () async {
    var history = false;
    Future<void> chain() async {
      await dbWriteQueue.run(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await dbWriteQueue.run(() => history = true);
    }

    unawaited(AppExitGlitch.track(chain()));

    expect(await AppExitGlitch.prepare(), AppExitStateGlitch.ready);
    expect(history, isTrue);
  });

  test('a tracked save chain that fails late is reported', () async {
    Future<void> chain() async {
      await dbWriteQueue.run(() {});
      await Future<void>.delayed(const Duration(milliseconds: 20));
      throw StateError('disk');
    }

    AppExitGlitch.track(chain()).ignore();

    expect(await AppExitGlitch.prepare(), AppExitStateGlitch.failed);
  });

  test('a tracked save chain that never ends times out', () async {
    final stuck = Completer<void>();
    addTearDown(stuck.complete);
    unawaited(AppExitGlitch.track(stuck.future));

    expect(
      await AppExitGlitch.prepare(limit: const Duration(milliseconds: 50)),
      AppExitStateGlitch.timedOut,
    );
  });

  test('unrelated writes that keep coming are not waited for', () async {
    var written = Completer<void>();
    final writer = Timer.periodic(
      const Duration(milliseconds: 1),
      (_) => unawaited(
        dbWriteQueue.run(() {
          if (!written.isCompleted) written.complete();
        }),
      ),
    );
    addTearDown(writer.cancel);
    await written.future;

    expect(await AppExitGlitch.prepare(), AppExitStateGlitch.ready);
    written = Completer<void>();
    await written.future;
  });

  test('a save that fails is reported and cancel gives the app back', () async {
    dbWriteQueue.run(() => throw StateError('disk')).ignore();

    expect(await AppExitGlitch.prepare(), AppExitStateGlitch.failed);

    AppExitGlitch.cancel();
    await Future<void>.delayed(Duration.zero);
    expect(seen.states.last, AppLifecycleState.resumed);
    expect(await AppExitGlitch.prepare(), AppExitStateGlitch.ready);
  });

  test(
    'a save that never ends times out and its late end changes nothing',
    () async {
      final stuck = Completer<void>();
      unawaited(dbWriteQueue.run(() => stuck.future));

      final state = await AppExitGlitch.prepare(
        limit: const Duration(milliseconds: 50),
      );
      expect(state, AppExitStateGlitch.timedOut);

      AppExitGlitch.cancel();
      await Future<void>.delayed(Duration.zero);
      seen.states.clear();
      stuck.complete();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(seen.states, isEmpty);
    },
  );

  test('cancel during prepare ends it as cancelled', () async {
    final stuck = Completer<void>();
    unawaited(dbWriteQueue.run(() => stuck.future));
    final preparing = AppExitGlitch.prepare();
    await Future<void>.delayed(const Duration(milliseconds: 10));

    AppExitGlitch.cancel();

    expect(await preparing, AppExitStateGlitch.cancelled);
    stuck.complete();
  });

  test('finish closes the players and gives up at the limit', () async {
    var closed = 0;
    await AppExitGlitch.finish(closePlayers: () async => closed++);
    expect(closed, 1);

    final stuck = Completer<void>();
    addTearDown(stuck.complete);
    await AppExitGlitch.finish(
      limit: const Duration(milliseconds: 50),
      closePlayers: () => stuck.future,
    );

    await AppExitGlitch.finish(
      closePlayers: () async => throw StateError('mpv'),
    );
  });

  test('players that close after the limit no longer clear the app', () async {
    final players = Completer<void>();
    await AppExitGlitch.finish(
      limit: const Duration(milliseconds: 20),
      closePlayers: () => players.future,
    );
    players.complete();
    await Future<void>.delayed(const Duration(milliseconds: 60));
    expect(WidgetsBinding.instance.platformDispatcher.onDrawFrame, isNull);
  });

  test(
    'a sync under way is waited for to its end and no new one starts',
    () async {
      final response = Completer<bool>();
      final sync = AppExitGlitch.sync(() => response.future);
      var started = false;
      var ready = false;
      final prepared = AppExitGlitch.prepare()..then((_) => ready = true);
      expect(await AppExitGlitch.sync(() async => started = true), isFalse);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(ready, isFalse);

      response.complete(true);
      expect(await prepared, AppExitStateGlitch.ready);
      expect(await sync, isTrue);
      expect(started, isFalse);

      AppExitGlitch.cancel();
      expect(await AppExitGlitch.sync(() async => started = true), isTrue);
    },
  );

  for (final end in <String, bool Function()>{
    'reports failure': () => false,
    'throws': () => throw StateError('network'),
  }.entries) {
    test('a sync under way that ${end.key} does not fail the '
        'preparation', () async {
      final response = Completer<void>();
      AppExitGlitch.sync(() => response.future.then((_) => end.value()))
          .ignore();
      final prepared = AppExitGlitch.prepare();
      response.complete();

      expect(await prepared, AppExitStateGlitch.ready);
    });
  }

  test('a local save that fails inside a sync is reported', () async {
    AppExitGlitch.sync(
      () => dbWriteQueue.run<bool>(() => throw StateError('disk')),
    ).ignore();

    expect(await AppExitGlitch.prepare(), AppExitStateGlitch.failed);
  });

  test('a sync whose server never answers does not hold the update to the '
      'limit', () async {
    final response = Completer<bool>();
    addTearDown(() => response.complete(true));
    unawaited(AppExitGlitch.sync(() => response.future));

    for (var attempt = 0; attempt < 2; attempt++) {
      expect(
        await AppExitGlitch.prepare(limit: const Duration(milliseconds: 100)),
        AppExitStateGlitch.ready,
      );
      AppExitGlitch.cancel();
    }
  });

  group('window', () {
    var destroys = 0;
    Completer<void>? destroying;

    setUp(() {
      destroys = 0;
      destroying = null;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'destroy') {
          destroys++;
          await destroying?.future;
        }
        return call.method == 'isFullScreen' ? true : null;
      });
    });

    test('a window resized right before an update is saved before the '
        'window goes', () async {
      final directory = await Directory.systemTemp.createTemp('exit-geometry-');
      final previous = WindowGeometryStore.file;
      final file = File('${directory.path}/window.json');
      WindowGeometryStore.file = () async => file;
      addTearDown(() async {
        WindowGeometryStore.file = previous;
        await directory.delete(recursive: true);
      });
      var savedFirst = false;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'destroy') savedFirst = file.existsSync();
        return switch (call.method) {
          'isFullScreen' || 'isMinimized' || 'isMaximized' => false,
          'getBounds' => {'x': 1.0, 'y': 2.0, 'width': 900.0, 'height': 700.0},
          _ => null,
        };
      });

      WindowGeometryStore.scheduleSave();
      expect(await AppExitGlitch.prepare(), AppExitStateGlitch.ready);
      await AppExitGlitch.close();
      expect(savedFirst, isTrue);
      await Future<void>.delayed(WindowGeometryStore.settleDelay);
    });

    test('closing the window does not wait for a sync', () async {
      final response = Completer<bool>();
      addTearDown(() => response.complete(true));
      unawaited(AppExitGlitch.sync(() => response.future));

      await AppExitGlitch.close(user: true);
      expect(destroys, 1);
    });

    test('a frame that never comes holds the close to the limit and its late '
        'arrival does not close again', () async {
      frames.cancel();
      await AppExitGlitch.close(
        user: true,
        limit: const Duration(milliseconds: 50),
      );
      expect(destroys, 1);

      for (var frame = 0; frame < 12; frame++) {
        _frame();
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      expect(destroys, 1);
    });

    test('the window is destroyed only after the app is off the screen and the '
        'raster thread has finished every empty frame', () async {
      final raster = <Completer<void>>[];
      messenger.setMockMethodCallHandler(SystemChannels.skia, (_) async {
        raster.add(Completer<void>());
        await raster.last.future;
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.skia, null),
      );
      var built = 0;
      SchedulerBinding.instance.addPersistentFrameCallback((_) => built++);
      final closing = AppExitGlitch.close(user: true);
      Future<void> frames(int count) async {
        while (raster.length < count) {
          await Future<void>.delayed(const Duration(milliseconds: 5));
        }
      }

      await frames(1);
      final last = built;
      for (var frame = 1; frame <= 8; frame++) {
        await frames(frame);
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(raster, hasLength(frame));
        expect(destroys, 0);
        raster.last.complete();
      }
      await closing;
      expect(raster, hasLength(8));
      expect(destroys, 1);
      expect(built, last);
    });

    test('a window that cannot be destroyed shows the app again', () async {
      var built = 0;
      SchedulerBinding.instance.addPersistentFrameCallback((_) => built++);
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'destroy') throw PlatformException(code: 'window');
        return call.method == 'isFullScreen' ? true : null;
      });

      await expectLater(
        AppExitGlitch.close(user: true),
        throwsA(isA<PlatformException>()),
      );
      final before = built;
      _frame();
      expect(built, before + 1);
    });

    test('an update cancelled while the screen is cleared shows the app '
        'again', () async {
      final raster = Completer<void>();
      var asked = 0;
      messenger.setMockMethodCallHandler(SystemChannels.skia, (_) async {
        asked++;
        await raster.future;
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.skia, null),
      );
      var built = 0;
      SchedulerBinding.instance.addPersistentFrameCallback((_) => built++);
      expect(await AppExitGlitch.prepare(), AppExitStateGlitch.ready);
      final closing = AppExitGlitch.close();
      while (asked == 0) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      AppExitGlitch.cancel();
      raster.complete();
      await closing;

      expect(destroys, 0);
      final before = built;
      _frame();
      expect(built, before + 1);
    });

    test('a window close under way refuses an update and survives its '
        'cancel', () async {
      final response = Completer<bool>();
      addTearDown(() => response.complete(true));
      unawaited(AppExitGlitch.sync(() => response.future));
      destroying = Completer<void>();
      final closing = AppExitGlitch.close(user: true);
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(destroys, 1);

      expect(await AppExitGlitch.prepare(), AppExitStateGlitch.cancelled);
      AppExitGlitch.cancel();
      expect(await AppExitGlitch.sync(() async => true), isFalse);
      expect(identical(AppExitGlitch.close(user: true), closing), isTrue);

      destroying!.complete();
      await closing;
      expect(destroys, 1);
    });

    test('a window close during an update preparation neither skips the '
        'sync nor closes, and the handover closes once', () async {
      final response = Completer<bool>();
      unawaited(AppExitGlitch.sync(() => response.future));
      var ready = false;
      final prepared = AppExitGlitch.prepare()..then((_) => ready = true);

      await AppExitGlitch.close(user: true);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(destroys, 0);
      expect(ready, isFalse);

      response.complete(true);
      expect(await prepared, AppExitStateGlitch.ready);
      await AppExitGlitch.close(user: true);
      expect(destroys, 0);

      destroying = Completer<void>();
      final closing = AppExitGlitch.close();
      expect(identical(AppExitGlitch.close(), closing), isTrue);
      await AppExitGlitch.close(user: true);
      destroying!.complete();
      await closing;
      expect(destroys, 1);
    });

    test('after an update preparation is cancelled the window closes '
        'again', () async {
      final stuck = Completer<void>();
      unawaited(dbWriteQueue.run(() => stuck.future));
      final prepared = AppExitGlitch.prepare();
      final handover = AppExitGlitch.close();
      await Future<void>.delayed(const Duration(milliseconds: 10));
      AppExitGlitch.cancel();
      expect(await prepared, AppExitStateGlitch.cancelled);
      await handover;
      expect(destroys, 0);

      stuck.complete();
      await AppExitGlitch.close(user: true);
      expect(destroys, 1);
    });
  });
}
