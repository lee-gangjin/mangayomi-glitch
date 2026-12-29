import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:mangayomi/core/navigation/app_navigator.dart';
import 'package:mangayomi/repositories/db_write_queue.dart';
import 'package:mangayomi/utils/window_geometry.dart';
import 'package:material_ui/material_ui.dart' show Colors;
import 'package:media_kit/media_kit.dart';
import 'package:shiori/shiori.dart';
import 'package:window_manager/window_manager.dart';

enum AppExitStateGlitch { ready, failed, timedOut, cancelled }

class AppExitGlitch {
  static const _limit = Duration(seconds: 8);
  static Future<AppExitStateGlitch>? _preparing;
  static Future<void>? _closing;
  static var _cancelled = Completer<void>();
  static const _clearFrames = 8;
  static final clearing = ValueNotifier(false);
  static void Function()? _restore;
  static final _saves = <Future<void>>{};
  static final _syncs = <Future<void>>{};

  static Future<void> hold() async {
    if (Platform.isLinux) await windowManager.setPreventClose(true);
  }

  static Future<AppExitStateGlitch> prepare({Duration limit = _limit}) {
    if (_preparing == null && _closing != null) {
      return Future.value(AppExitStateGlitch.cancelled);
    }
    return _preparing ??= _prepare(limit, true);
  }

  static Future<T> track<T>(Future<T> save) {
    _hold(
      _saves,
      save.then<void>(
        (_) {},
        onError: (_) {
          dbWriteQueue.failuresGlitch++;
        },
      ),
    );
    return save;
  }

  static Future<bool> sync(Future<bool> Function() run) {
    if (_preparing != null || _closing != null) return Future.value(false);
    final done = run();
    _hold(_syncs, done.then<void>((_) {}, onError: (_) {}));
    return done;
  }

  static void _hold(Set<Future<void>> held, Future<void> ended) {
    held.add(ended);
    ended.whenComplete(() => held.remove(ended));
  }

  static void cancel() {
    if (_preparing == null) return;
    _cancelled.complete();
    _cancelled = Completer<void>();
    _preparing = null;
    _closing = null;
    _lifecycle(ui.AppLifecycleState.resumed);
  }

  static Future<void> finish({
    Duration limit = _limit,
    Future<void> Function() closePlayers = NativePlayer.closeAllGlitch,
  }) {
    var late = false;
    return closePlayers()
        .then((_) => _cleared(() => late))
        .timeout(limit, onTimeout: () => late = true)
        .catchError((_) {});
  }

  static Future<void> _cleared(bool Function() late) async {
    if (late()) return;
    clearing.value = true;
    SchedulerBinding.instance.scheduleForcedFrame();
    await SchedulerBinding.instance.endOfFrame;
    if (late()) return;
    final dispatcher = SchedulerBinding.instance.platformDispatcher;
    final (begin, draw) = (dispatcher.onBeginFrame, dispatcher.onDrawFrame);
    _restore = () {
      dispatcher
        ..onBeginFrame = begin
        ..onDrawFrame = draw
        ..scheduleFrame();
    };
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder).drawColor(
      navigatorKey.currentContext?.shiori.color.ink0 ?? Colors.black,
      ui.BlendMode.src,
    );
    final ground = recorder.endRecording();
    dispatcher.onBeginFrame = (_) {};
    for (var frame = 0; frame < _clearFrames && !late(); frame++) {
      final drawn = Completer<void>();
      dispatcher
        ..onDrawFrame = () {
          final builder = ui.SceneBuilder()..addPicture(ui.Offset.zero, ground);
          final scene = builder.build();
          dispatcher.implicitView?.render(scene);
          scene.dispose();
          if (!drawn.isCompleted) drawn.complete();
        }
        ..scheduleFrame();
      await drawn.future;
      await SystemChannels.skia.invokeMethod<void>(
        'Skia.setResourceCacheMaxBytes',
        1 << 26,
      );
    }
  }

  static Future<void> close({bool user = false, Duration limit = _limit}) {
    if (user && _preparing != null) return Future.value();
    if (_closing != null) return _closing!;
    late final Future<void> closing;
    closing = _close(limit).whenComplete(() {
      if (identical(_closing, closing)) _closing = null;
    });
    return _closing = closing;
  }

  static Future<void> _close(Duration limit) async {
    final request = _cancelled;
    final state = await (_preparing ?? _prepare(_limit, false));
    if (state == AppExitStateGlitch.cancelled) return;
    await finish(limit: limit);
    try {
      if (identical(request, _cancelled)) return await windowManager.destroy();
    } catch (_) {
      _resume();
      rethrow;
    }
    _resume();
  }

  static void _resume() {
    clearing.value = false;
    _restore?.call();
  }

  static Future<AppExitStateGlitch> _prepare(
    Duration limit,
    bool update,
  ) async {
    final cancelled = _cancelled.future;
    final failed = dbWriteQueue.failuresGlitch;
    _lifecycle(ui.AppLifecycleState.paused);
    return Future.any([
      _saved(failed, update ? limit ~/ 2 : null).then(
        (saved) => saved ? AppExitStateGlitch.ready : AppExitStateGlitch.failed,
      ),
      cancelled.then((_) => AppExitStateGlitch.cancelled),
    ]).timeout(limit, onTimeout: () => AppExitStateGlitch.timedOut);
  }

  static Future<bool> _saved(int failed, Duration? syncLimit) async {
    await Future<void>.delayed(Duration.zero);
    if (syncLimit != null) {
      await WindowGeometryStore.save();
      await Future.wait(_syncs).timeout(syncLimit, onTimeout: () => const []);
    }
    await dbWriteQueue.run(() {});
    while (_saves.isNotEmpty) {
      await Future.wait(_saves);
    }
    return dbWriteQueue.failuresGlitch == failed;
  }

  static void _lifecycle(ui.AppLifecycleState state) => ui.channelBuffers.push(
    SystemChannels.lifecycle.name,
    const StringCodec().encodeMessage('$state'),
    (_) {},
  );
}
