import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/glitch/services/cast/controller_glitch.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
// ignore: implementation_imports
import 'package:media_kit_video/src/video_controller/android_video_controller/android_video_controller.dart';
import 'package:mangayomi/glitch/modules/anime/external_display_glitch.dart';

class _Cast extends Fake with ChangeNotifier implements CastControllerGlitch {
  @override
  bool connected = false;

  void simulateConnection() {
    connected = true;
    notifyListeners();
  }
}

class _Pip extends Fake implements PictureInPictureController {
  bool auto = true;
  @override
  Future<bool> isActive() async => false;
  @override
  Future<bool> isSupported() async => true;
  @override
  Future<void> setAutoEnter({required bool enabled}) async => auto = enabled;
}

class _Android extends Fake implements AndroidVideoController {
  final surfaces = <int?>[];
  @override
  Future<void> setDisplayGlitch(int? value) async => surfaces.add(value);
}

class _Mpv extends Fake implements NativePlayer {
  final options = <String, String>{};
  @override
  Future<int> get handle async => 72;
  @override
  Future<void> setProperty(
    String property,
    String value, {
    bool waitForInitialization = true,
  }) async {
    options[property] = value;
  }
}

class _Video extends Fake implements VideoController {
  final output = _Android();
  final mpv = _Mpv();
  @override
  late final player = Player(platformPlayer: mpv);
  @override
  final _Pip pictureInPicture = _Pip();
  @override
  late final platform = Completer<PlatformVideoController>()..complete(output);
  @override
  final rect = ValueNotifier<Rect?>(const Rect.fromLTWH(0, 0, 1280, 720));
  @override
  bool externalDisplayGlitch = false;
  @override
  Future<void> get waitUntilFirstFrameRendered async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('one handle switches surfaces, keeps subtitles and hands off only to the next episode', () async {
    const channel = MethodChannel('glitch/external_display');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return switch (call.method) {
        'watch' => true,
        'attach' => 419,
        _ => null,
      };
    });
    final cast = _Cast();
    final video = _Video();
    final first = ExternalDisplayGlitch(
      video,
      cast,
      false,
      () async {},
      () {},
      1,
    );
    addTearDown(first.close);
    await Future<void>.delayed(Duration.zero);
    await first.route.select(true);
    expect(video.output.surfaces, [419]);
    expect(video.pictureInPicture.auto, isFalse);
    expect(video.mpv.options['sub-visibility'], 'yes');
    expect(calls.last.arguments, {'handle': 72, 'width': 1280, 'height': 720});
    Future<void> event(String method, Object value) async {
      await messenger.handlePlatformMessage(
        channel.name,
        channel.codec.encodeMethodCall(MethodCall(method, value)),
        (_) {},
      );
      await Future<void>.delayed(Duration.zero);
    }

    await event('lost', 71);
    expect(first.route.active, isTrue);
    await event('available', false);
    expect(video.output.surfaces, [419, null]);
    expect(video.pictureInPicture.auto, isTrue);
    expect(video.mpv.options['sub-visibility'], 'no');
    await event('available', true);
    expect(first.route.active, isFalse);
    await first.route.select(true);
    ExternalDisplayGlitch.handoff(2);
    await first.close();
    final next = _Video();
    final second = ExternalDisplayGlitch(
      next,
      cast,
      true,
      () async {},
      () {},
      2,
    );
    addTearDown(second.close);
    await Future<void>.delayed(Duration.zero);
    expect(second.route.active, isTrue);
    expect(next.mpv.options, isEmpty);
    second.lifecycle(AppLifecycleState.paused);
    await Future<void>.delayed(Duration.zero);
    expect(second.route.active, isFalse);
    second.lifecycle(AppLifecycleState.resumed);
    await Future<void>.delayed(Duration.zero);
    await second.route.select(true);
    cast.simulateConnection();
    await Future<void>.delayed(Duration.zero);
    expect(second.route.active, isFalse);
    expect(next.output.surfaces, [419, null, 419, null]);
    await second.close();
    expect(calls.last.method, 'unwatch');
  });

  test(
    'unplug while attaching restores once and permits explicit reconnect',
    () async {
      final ready = Completer<void>();
      final calls = <String>[];
      final route = DisplayRouteGlitch(
        () async {
          calls.add('attach');
          await ready.future;
        },
        () async => calls.add('detach'),
        () {},
        (error) => fail('$error'),
      );
      final attaching = route.select(true);
      expect(route.busy, isTrue);
      final unplugged = route.select(false);
      ready.complete();
      await Future.wait([attaching, unplugged]);
      expect(route.active, isFalse);
      expect(route.busy, isFalse);
      expect(calls, ['attach', 'detach']);
      await route.select(true);
      await route.select(true);
      expect(route.active, isTrue);
      expect(calls, ['attach', 'detach', 'attach']);
    },
  );

  test('partial attachment rolls back before retrying', () async {
    var attempts = 0;
    final calls = <String>[];
    final route = DisplayRouteGlitch(
      () async {
        if (++attempts == 1) throw StateError('surface');
      },
      () async => calls.add('restore'),
      () {},
      (_) => calls.add('failed'),
    );
    await route.select(true);
    expect(calls, ['restore', 'failed']);
    expect(route.active, isFalse);
    await route.select(true);
    expect(route.active, isTrue);
  });

  test(
    'background and cast interruptions during a return are idempotent',
    () async {
      final done = Completer<void>();
      var releases = 0;
      final route = DisplayRouteGlitch(
        () async {},
        () async {
          releases++;
          await done.future;
        },
        () {},
        (error) => fail('$error'),
      );
      await route.select(true);
      final returning = route.select(false);
      final paused = route.select(false);
      done.complete();
      await Future.wait([returning, paused]);
      expect(releases, 1);
      expect(route.active, isFalse);
    },
  );
}
