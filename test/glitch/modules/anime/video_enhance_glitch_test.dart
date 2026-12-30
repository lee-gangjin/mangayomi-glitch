import 'dart:async';
import 'dart:io';

import 'package:bot_toast/bot_toast.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit_video/media_kit_video.dart';
// ignore: implementation_imports
import 'package:media_kit_video/src/video_controller/android_video_controller/android_video_controller.dart';
// ignore: depend_on_referenced_packages
import 'package:synchronized/synchronized.dart';
import 'package:mangayomi/glitch/modules/anime/video_enhance_glitch.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
// ignore: depend_on_referenced_packages
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

class _Mpv extends Fake implements NativePlayer {
  final values = <String, String>{};
  bool reject = false;
  @override
  Future<int> get handle async => 17;
  @override
  Future<String> getProperty(
    String property, {
    bool waitForInitialization = true,
  }) async => values[property] ?? '';
  @override
  Future<void> setProperty(
    String property,
    String value, {
    bool waitForInitialization = true,
  }) async {
    if (!reject) values[property] = value;
  }
}

class _Android extends Fake implements AndroidVideoController {
  _Android([_Mpv? mpv]) : platform = mpv ?? _Mpv();
  @override
  final _Mpv platform;
  @override
  final lock = Lock();
  @override
  final rect = ValueNotifier<Rect?>(const Rect.fromLTWH(0, 0, 640, 360));
  @override
  final configuration = const VideoControllerConfiguration(vo: 'gpu-next');
  @override
  bool softwareFallbackGlitch = false;
  @override
  StreamSubscription<VideoParams>? videoParamsSubscription;
  Future<void> close() async {
    await videoParamsSubscription?.cancel();
    rect.dispose();
  }

  int detaches = 0;
  @override
  Future<void> setProperty(String key, String value) async {
    if (key == 'vo' && value == 'null') detaches++;
    await platform.setProperty(key, value);
  }

  @override
  Future<void> widListener({bool switching = false}) =>
      lock.synchronized(() async {
        final size = rect.value!;
        platform.values['vo'] = configuration.vo!;
        platform.values['android-surface-size'] =
            '${size.width.toInt()}x${size.height.toInt()}';
      });
}

class _Paths extends PathProviderPlatform {
  _Paths(this.path);
  final String path;
  @override
  Future<String?> getApplicationSupportPath() async => path;
}

class _LiveMpv extends _Mpv {
  _LiveMpv(this.decoded);
  final void Function(String format) decoded;
  Timer? _decoding;
  int detaches = 0;
  @override
  Future<void> observeProperty(
    String property,
    Future<void> Function(String) listener, {
    bool waitForInitialization = true,
  }) async {}
  @override
  Future<void> setProperty(
    String property,
    String value, {
    bool waitForInitialization = true,
  }) async {
    if (values[property] == value) return;
    values[property] = value;
    if (property == 'vo' && value == 'null') detaches++;
    if (property == 'vo' || property == 'hwdec') decode();
  }

  void decode() {
    _decoding?.cancel();
    _decoding = Timer(const Duration(milliseconds: 20), () {
      final direct = values['hwdec'] == 'mediacodec';
      decoded(
        !direct
            ? 'nv12'
            : values['vo'] == 'null'
            ? 'yuv420p'
            : 'mediacodec',
      );
    });
  }
}

class _LiveAndroid extends _Android {
  _LiveAndroid(super.mpv);
  @override
  Future<void> widListener({bool switching = false}) =>
      lock.synchronized(() async {
        final size = rect.value!;
        await platform.setProperty('vo', 'null');
        platform.values['android-surface-size'] =
            '${size.width.toInt()}x${size.height.toInt()}';
        await platform.setProperty('vo', configuration.vo!);
      });
}

class _Streams extends Fake implements PlayerStream {
  final params = StreamController<VideoParams>.broadcast();
  final logs = StreamController<PlayerLog>.broadcast();
  Future<void> close() async {
    await params.close();
    await logs.close();
  }

  @override
  Stream<VideoParams> get videoParams => params.stream;
  @override
  Stream<PlayerLog> get log => logs.stream;
}

class _Player extends Fake implements Player {
  @override
  final _Streams stream = _Streams();
  @override
  late final _LiveMpv platform = _LiveMpv(decoded);
  @override
  PlayerState state = const PlayerState();
  Size size = const Size(1920, 1080);

  void decoded(String format) {
    final params = VideoParams(
      pixelformat: format,
      w: size.width.toInt(),
      h: size.height.toInt(),
      dw: size.width.toInt(),
      dh: size.height.toInt(),
      rotate: 0,
    );
    state = state.copyWith(videoParams: params);
    stream.params.add(params);
  }
}

class _Controller extends Fake implements VideoController {
  _Controller(this.android);
  final _LiveAndroid android;
  @override
  late final platform = Completer<PlatformVideoController>()..complete(android);
  @override
  ValueNotifier<Rect?> get rect => android.rect;
}

class _LinuxMpv extends _Mpv {
  _LinuxMpv(String hwdec) {
    values['hwdec'] = hwdec;
  }
  final filters = <String>[];
  final decoders = <String>[];
  Future<void> Function(String)? fps;
  bool refuse = false;

  bool get _inMemory =>
      values['hwdec'] == 'no' || values['hwdec']!.endsWith('-copy');

  @override
  Future<void> setProperty(
    String property,
    String value, {
    bool waitForInitialization = true,
  }) async {
    if (property == 'hwdec') {
      decoders.add(value);
      if (!value.endsWith('-copy') && value != 'no' && filters.isNotEmpty) {
        fail('direct decoding came back while a filter still ran');
      }
    }
    await super.setProperty(property, value);
  }

  @override
  Future<void> observeProperty(
    String property,
    Future<void> Function(String) listener, {
    bool waitForInitialization = true,
  }) async {
    if (property != 'container-fps') return;
    fps = listener;
    await listener('24.000000');
  }

  @override
  Future<void> command(
    List<String> command, {
    bool waitForInitialization = true,
  }) async {
    if (command[1] == 'remove') return filters.clear();
    if (refuse) throw StateError('refused');
    expect(_inMemory, isTrue, reason: 'mpv disables this filter on GPU frames');
    filters.add(command[2]);
  }
}

class _LinuxPlayer extends Fake implements Player {
  _LinuxPlayer(String hwdec) : platform = _LinuxMpv(hwdec);
  @override
  final _Streams stream = _Streams();
  @override
  final _LinuxMpv platform;
  @override
  PlayerState state = const PlayerState();
}

class _LinuxOutput extends Fake implements PlatformVideoController {
  _LinuxOutput(bool hardware)
    : configuration = VideoControllerConfiguration(
        enableHardwareAcceleration: hardware,
      );
  @override
  final VideoControllerConfiguration configuration;
  @override
  bool softwareFallbackGlitch = false;
}

class _LinuxController extends Fake implements VideoController {
  _LinuxController(bool hardware)
    : platform = Completer()..complete(_LinuxOutput(hardware));
  @override
  final Completer<PlatformVideoController> platform;
  @override
  final rect = ValueNotifier<Rect?>(null);
  @override
  Future<void> get waitUntilFirstFrameRendered async {}
  @override
  Future<void> setSize({int? width, int? height}) async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'upscale off never reactivates a bundled preset or clears a custom chain',
    () async {
      const key = 'glsl-shaders';
      for (final mode in [
        VideoUpscaleModeGlitch.fsr,
        ...VideoUpscaleModeGlitch.presets,
      ]) {
        final mpv = _Mpv();
        final original = mode
            .shaders(mobile: false)
            .map((name) => '~~/shaders/$name')
            .join(';');
        mpv.values[key] = original;
        await ShaderOverrideGlitch().set(mpv, null);
        expect(mpv.values[key], isEmpty);
        for (final external in [original, '$original;/custom.glsl']) {
          mpv.values[key] = external;
          final output = ShaderOverrideGlitch();
          await output.set(mpv, '/active.glsl');
          await output.set(mpv, null);
          expect(mpv.values[key], external == original ? '' : external);
        }
      }
    },
  );
  test(
    'explicit upscale values and old preset names survive fresh containers',
    () async {
      final dir = await Directory.systemTemp.createTemp('preset_read');
      final old = PathProviderPlatform.instance;
      PathProviderPlatform.instance = _Paths(dir.path);
      addTearDown(() async {
        PathProviderPlatform.instance = old;
        await dir.delete(recursive: true);
      });
      final file = File('${dir.path}/${VideoUpscaleModeGlitch.file}');
      for (final pair in <String, VideoUpscaleModeGlitch>{
        'off': .off,
        'anime4k': .anime4k,
        'AMD FSR': .fsr,
        'unsupported/custom': .off,
        'animeAFast': .animeAFast,
        'Anime4K: Mode A (HQ)': .animeAHQ,
      }.entries) {
        await file.writeAsString(pair.key);
        final ref = ProviderContainer();
        try {
          expect(
            await ref.read(videoUpscaleModeProviderGlitch.future),
            pair.value,
          );
          expect(
            ref.read(effectiveVideoUpscaleProviderGlitch(null)).requireValue,
            pair.value,
          );
          expect(await file.readAsString(), pair.key);
        } finally {
          ref.dispose();
        }
      }
    },
  );

  test(
    'shader changes preserve the external list and failed restores can retry',
    () async {
      final mpv = _Mpv();
      const key = 'glsl-shaders';
      final shaders = ShaderOverrideGlitch();
      mpv.values[key] = '/a.glsl:/b.glsl';
      await shaders.set(mpv, '/anime.glsl');
      await shaders.set(mpv, '/fsr.glsl');
      expect(mpv.values[key], '/fsr.glsl');
      await shaders.set(mpv, '');
      expect(mpv.values[key], isEmpty);
      await shaders.set(mpv, '/art.glsl');
      mpv.reject = true;
      await expectLater(shaders.set(mpv, null), throwsStateError);
      expect(shaders.active, isTrue);
      mpv.reject = false;
      await shaders.set(mpv, null);
      expect(mpv.values[key], '/a.glsl:/b.glsl');
      expect(shaders.active, isFalse);
      mpv.values[key] = '';
      await shaders.set(mpv, '/art.glsl');
      await shaders.set(mpv, null);
      expect(mpv.values[key], isEmpty);
    },
  );

  test(
    'copy decoding respects disabled acceleration and current decoder',
    () async {
      expect(playbackHwdecGlitch('auto', false, planarHwdecGlitch), 'auto');
      expect(playbackHwdecGlitch('no', true, planarHwdecGlitch), 'no');
      expect(
        playbackHwdecGlitch('auto', true, planarHwdecGlitch),
        planarHwdecGlitch,
      );
      expect(planarVideoGlitch('mediacodec'), isTrue);
      expect(planarVideoGlitch('nv12'), isTrue);
      expect(planarVideoGlitch('yuv420p10'), isTrue);
      expect(planarVideoGlitch('rgba'), isFalse);
      final mpv = _Mpv();
      var chosen = 'mediacodec';
      final decoder = DecoderOverrideGlitch(() => chosen);
      Future<String?> set(bool copy) async {
        await decoder.set(mpv, copy: copy);
        return mpv.values['hwdec'];
      }

      mpv.values['hwdec'] = 'no';
      expect(await set(true), 'no');
      expect(await set(false), 'no');
      mpv.values['hwdec'] = 'mediacodec';
      expect(await set(true), planarHwdecGlitch);
      expect(await set(true), planarHwdecGlitch);
      mpv.reject = true;
      await expectLater(set(false), throwsStateError);
      mpv.reject = false;
      expect(await set(false), 'mediacodec');
      await set(true);
      chosen = 'auto';
      expect(await set(false), 'auto');
      await set(true);
      chosen = 'no';
      mpv.values['hwdec'] = 'no';
      expect(await set(false), 'no');
    },
  );

  test('Android resize checks the latest target under lock and recovers a lost callback', () async {
    final android = _Android();
    final stream = StreamController<VideoParams>();
    android.videoParamsSubscription = stream.stream.listen((_) {});
    addTearDown(() async {
      await android.close();
      await stream.close();
    });
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const channel = VideoEnhanceRuntimeGlitch.channel;
    var fail = false;
    var lost = false;
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'VideoOutputManager.SetSurfaceSize');
      if (fail) throw PlatformException(code: 'surface');
      if (lost) return null;
      final args = call.arguments as Map;
      final rect = Rect.fromLTWH(
        0,
        0,
        double.parse(args['width']),
        double.parse(args['height']),
      );
      if (android.rect.value == rect) return null;
      android.rect.value = rect;
      unawaited(android.widListener());
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    const params = VideoParams(dw: 640, dh: 360);
    var current = true;
    Future<void> resize(bool on) => syncAndroidSurfaceGlitch(
      android,
      params,
      on: on,
      current: () => current,
    );
    await Future.wait([resize(true), resize(true)]);
    expect(android.detaches, 1);
    expect(android.platform.values['vo'], 'gpu-next');
    expect(android.videoParamsSubscription?.isPaused, isTrue);
    final blocked = Completer<void>();
    final holding = android.lock.synchronized(() => blocked.future);
    final stale = resize(false);
    await Future<void>.delayed(Duration.zero);
    current = false;
    blocked.complete();
    await holding;
    await stale;
    expect(android.detaches, 1);
    expect(android.videoParamsSubscription?.isPaused, isTrue);
    current = true;
    await resize(true);
    fail = true;
    await expectLater(resize(false), throwsA(isA<PlatformException>()));
    expect(android.platform.values['vo'], 'gpu-next');
    expect(android.videoParamsSubscription?.isPaused, isFalse);
    fail = false;
    lost = true;
    await expectLater(resize(false), throwsA(isA<TimeoutException>()));
    expect(android.platform.values['vo'], 'gpu-next');
    expect(android.videoParamsSubscription?.isPaused, isFalse);
    lost = false;
    await resize(false);
    expect(android.platform.values['android-surface-size'], '640x360');
    expect(android.videoParamsSubscription?.isPaused, isFalse);
    android.platform.values['android-surface-size'] = '1280x720';
    await expectLater(resize(false), throwsStateError);
    expect(android.platform.values['android-surface-size'], '640x360');
  });

  test('2x stops at the size limit and original 4K can still be restored', () {
    expect(
      shaderOutputSizeGlitch(const VideoParams(dw: 2048, dh: 1080), on: true),
      (4096, 2160),
    );
    expect(
      shaderOutputSizeGlitch(const VideoParams(dw: 2049, dh: 1080), on: true),
      isNull,
    );
    const large = VideoParams(dw: 3840, dh: 2160);
    expect(
      androidSurfaceSizeGlitch(
        large,
        const Rect.fromLTWH(0, 0, 1280, 720),
        on: false,
      ),
      (3840, 2160),
    );
  });
  test(
    'shader output is twice the displayed video, only while shaders run',
    () {
      const params = VideoParams(dw: 640, dh: 360, rotate: 0);
      expect(shaderOutputSizeGlitch(params, on: true), (1280, 720));
      expect(shaderOutputSizeGlitch(params, on: false), isNull);
      expect(
        shaderOutputSizeGlitch(
          const VideoParams(dw: 640, dh: 360, rotate: 90),
          on: true,
        ),
        (720, 1280),
      );
      expect(shaderOutputSizeGlitch(const VideoParams(), on: true), isNull);
    },
  );

  test('android surface follows the shader state once the video is sized', () {
    const params = VideoParams(dw: 640, dh: 360, rotate: 0);
    const video = Rect.fromLTWH(0, 0, 640, 360);
    const twice = Rect.fromLTWH(0, 0, 1280, 720);
    expect(androidSurfaceSizeGlitch(params, video, on: true), (1280, 720));
    expect(androidSurfaceSizeGlitch(params, twice, on: true), isNull);
    expect(androidSurfaceSizeGlitch(params, twice, on: false), (640, 360));
    expect(androidSurfaceSizeGlitch(params, video, on: false), isNull);
    expect(androidSurfaceSizeGlitch(params, null, on: true), isNull);
    expect(
      androidSurfaceSizeGlitch(
        params,
        const Rect.fromLTWH(0, 0, 1, 1),
        on: true,
      ),
      isNull,
    );
  });

  test(
    'own shader files ship on every platform and need no compute support',
    () {
      expect(
        File('pubspec.yaml').readAsLinesSync(),
        contains('    - assets/video_shaders_glitch/'),
      );
      for (final name in ownShadersGlitch) {
        final source = File('assets/video_shaders_glitch/$name')
            .readAsStringSync();
        expect(source, contains('//!HOOK'));
        expect(source, isNot(contains('//!COMPUTE')));
      }
      for (final mobile in [true, false]) {
        expect(
          ownShadersGlitch,
          containsAll(VideoUpscaleModeGlitch.artcnn.shaders(mobile: mobile)),
        );
      }
    },
  );

  test('a luma shader ends in one component outside gpu-next, earlier passes keep theirs', () {
    const pass = '//!HOOK LUMA\n//!COMPONENTS 4\nvec4 hook() {}\n';
    expect(
      lumaShaderGlitch('$pass$pass'),
      '$pass${pass.replaceFirst('4', '1')}',
    );
    expect(lumaShaderGlitch('//!HOOK MAIN\n'), '//!HOOK MAIN\n');
    final own = lumaShaderGlitch(
      File('assets/video_shaders_glitch/${ownShadersGlitch.single}')
          .readAsStringSync(),
    ).split('//!DESC').last;
    expect(own, contains('//!HOOK LUMA'));
    expect(own, contains('//!COMPONENTS 1'));
  });

  test('frame doubler filter doubles the source fps under our label', () {
    expect(
      frameDoublerFilterGlitch(VideoInterpolationModeGlitch.framerate, 23.976),
      '@glitchfi:framerate=fps=47.952',
    );
    expect(
      frameDoublerFilterGlitch(
        VideoInterpolationModeGlitch.vtFrameInterpolation,
        30,
      ),
      '@glitchfi:vt_interpolate',
    );
  });

  test('upscale modes: chains per model and device class, VideoToolbox only on Apple', () {
    expect(
      VideoUpscaleModeGlitch.anime4k.shaders(mobile: false).first,
      'Anime4K_Clamp_Highlights.glsl',
    );
    expect(VideoUpscaleModeGlitch.off.shaders(mobile: true), isEmpty);
    expect(VideoUpscaleModeGlitch.choices(VideoPlatformGlitch.windows), [
      VideoUpscaleModeGlitch.off,
      VideoUpscaleModeGlitch.anime4k,
      VideoUpscaleModeGlitch.fsr,
      VideoUpscaleModeGlitch.artcnn,
      VideoUpscaleModeGlitch.anime4kRestore,
    ]);
    expect(VideoUpscaleModeGlitch.choices(VideoPlatformGlitch.android), [
      VideoUpscaleModeGlitch.off,
      VideoUpscaleModeGlitch.anime4k,
      VideoUpscaleModeGlitch.fsr,
      VideoUpscaleModeGlitch.artcnn,
      VideoUpscaleModeGlitch.anime4kRestore,
    ]);
    for (final mobile in [true, false]) {
      expect(VideoUpscaleModeGlitch.anime4kRestore.shaders(mobile: mobile), [
        'Anime4K_Denoise_Bilateral_Mean.glsl',
        'Anime4K_Restore_CNN_M.glsl',
        ...VideoUpscaleModeGlitch.anime4k.shaders(mobile: mobile),
      ]);
    }
    expect(VideoUpscaleModeGlitch.metalFx.native, 'metalfx');
    expect(VideoUpscaleModeGlitch.anime4k.native, '');
  });

  test('the frame doubler goes when as many frames drop as it adds', () {
    expect(frameDoublerOverloadedGlitch(119, 30), isFalse);
    expect(frameDoublerOverloadedGlitch(120, 30), isTrue);
    expect(frameDoublerOverloadedGlitch(500, 0), isFalse);
  });

  test(
    'every interpolation runs as an mpv filter, ahead of any enlargement',
    () {
      for (final mode in VideoInterpolationModeGlitch.values) {
        expect(mode.filter == null, mode == VideoInterpolationModeGlitch.off);
      }
    },
  );

  test('interpolation choices per platform', () {
    expect(VideoInterpolationModeGlitch.choices(VideoPlatformGlitch.apple), [
      VideoInterpolationModeGlitch.off,
      VideoInterpolationModeGlitch.vtFrameInterpolation,
    ]);
    expect(VideoInterpolationModeGlitch.choices(VideoPlatformGlitch.windows), [
      VideoInterpolationModeGlitch.off,
      VideoInterpolationModeGlitch.framerate,
    ]);
    expect(VideoInterpolationModeGlitch.choices(VideoPlatformGlitch.linux), [
      VideoInterpolationModeGlitch.off,
      VideoInterpolationModeGlitch.framerate,
    ]);
    expect(VideoInterpolationModeGlitch.choices(VideoPlatformGlitch.android), [
      VideoInterpolationModeGlitch.off,
    ]);
  });

  test('overlay lines show source → shown values only when they differ', () {
    const stats = VideoStatsGlitch(
      sourceFps: 23.976,
      shownFps: 47.952,
      width: 1280,
      height: 720,
      outputWidth: 1920,
      outputHeight: 1080,
      upscale: 'VTSuperResolution 1.5x',
      interpolation: 'VTFrameInterpolation',
    );
    expect(stats.lines(true), [
      '프레임 23.98 → 47.95',
      '해상도 1280×720 → 1920×1080',
      '업스케일 VTSuperResolution 1.5x',
      '보간 VTFrameInterpolation',
    ]);
    const plain = VideoStatsGlitch(
      sourceFps: 24,
      shownFps: 24,
      width: 1920,
      height: 1080,
      outputWidth: 0,
      outputHeight: 0,
      upscale: '',
      interpolation: '',
    );
    expect(plain.lines(false), [
      'fps 24',
      'size 1920×1080',
      'upscale off',
      'interp off',
    ]);
  });

  testWidgets(
    'Android upscale settles through every change and gives everything back',
    (tester) async {
      final dir = Directory.systemTemp.createTempSync('video_enhance_glitch');
      final oldPaths = PathProviderPlatform.instance;
      PathProviderPlatform.instance = _Paths(dir.path);
      addTearDown(() {
        PathProviderPlatform.instance = oldPaths;
        dir.deleteSync(recursive: true);
      });
      late WidgetRef ref;
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            builder: BotToastInit(),
            home: Consumer(
              builder: (_, value, _) {
                ref = value;
                return const SizedBox();
              },
            ),
          ),
        ),
      );
      await tester.runAsync(() async {
        final player = _Player();
        final mpv = player.platform;
        final android = _LiveAndroid(mpv);
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        var stuck = false;
        messenger.setMockMethodCallHandler(VideoEnhanceRuntimeGlitch.channel, (
          call,
        ) async {
          final args = call.arguments as Map;
          await Future<void>.delayed(const Duration(milliseconds: 40));
          if (stuck) return null;
          android.rect.value = Rect.fromLTWH(
            0,
            0,
            double.parse(args['width']),
            double.parse(args['height']),
          );
          unawaited(android.widListener());
          return null;
        });
        mpv.values.addAll({
          'hwdec': 'mediacodec',
          'vo': 'gpu-next',
          'glsl-shaders': '/mine.glsl',
        });
        android.rect.value = const Rect.fromLTWH(0, 0, 1920, 1080);
        player.decoded('mediacodec');
        await ref.read(videoUpscaleModeProviderGlitch.future);
        final runtime = VideoEnhanceRuntimeGlitch(
          ref,
          player,
          controller: _Controller(android),
          hwdec: () => 'mediacodec',
          platform: VideoPlatformGlitch.android,
        );
        Future<void> pick(VideoUpscaleModeGlitch mode) async {
          await ref.read(videoUpscaleModeProviderGlitch.notifier).set(mode);
        }

        Future<void> settles(
          String shader,
          String surface,
          String hwdec, {
          int within = 3,
        }) async {
          bool done() =>
              mpv.values['glsl-shaders']!.contains(shader) &&
              mpv.values['android-surface-size'] == surface &&
              mpv.values['vo'] == 'gpu-next' &&
              mpv.values['hwdec'] == hwdec;
          for (var i = 0; i < 250 && !done(); i++) {
            await Future<void>.delayed(const Duration(milliseconds: 20));
          }
          await Future<void>.delayed(const Duration(milliseconds: 300));
          final detaches = mpv.detaches;
          await Future<void>.delayed(const Duration(milliseconds: 300));
          expect(mpv.values['glsl-shaders'], contains(shader));
          expect(mpv.values['android-surface-size'], surface);
          expect(mpv.values['vo'], 'gpu-next');
          expect(mpv.values['hwdec'], hwdec);
          expect(mpv.detaches, detaches);
          expect(detaches, lessThanOrEqualTo(within));
          mpv.detaches = 0;
        }

        await pick(VideoUpscaleModeGlitch.anime4k);
        await settles('Anime4K', '3840x2160', 'mediacodec');
        await pick(VideoUpscaleModeGlitch.fsr);
        await settles('FSR', '3840x2160', planarHwdecGlitch);
        await pick(VideoUpscaleModeGlitch.artcnn);
        await settles('ArtCNN', '3840x2160', planarHwdecGlitch);
        await ref
            .read(
              videoEnhanceProviderGlitch(VideoEnhanceGlitch.overlay).notifier,
            )
            .set(true);
        Future<void> shows(Matcher upscale) async {
          await Future<void>.delayed(const Duration(milliseconds: 1200));
          expect(runtime.stats.value?.upscale, upscale);
        }

        await shows(startsWith('ArtCNN'));
        for (final line in File(
          mpv.values['glsl-shaders']!,
        ).readAsLinesSync().take(60)) {
          player.stream.logs.add(
            PlayerLog(prefix: 'vo/gpu', level: 'error', text: '[ 40] $line'),
          );
        }
        await shows(anyOf('적용 실패', 'Failed'));
        await pick(VideoUpscaleModeGlitch.anime4k);
        await settles('Anime4K', '3840x2160', 'mediacodec');
        await pick(VideoUpscaleModeGlitch.anime4kRestore);
        await settles('Anime4K_Restore_CNN_M', '3840x2160', 'mediacodec');
        await pick(VideoUpscaleModeGlitch.off);
        await settles('/mine.glsl', '1920x1080', 'mediacodec');
        await shows(anyOf('외부 셰이더', 'External shaders'));

        stuck = true;
        await pick(VideoUpscaleModeGlitch.fsr);
        await Future<void>.delayed(const Duration(milliseconds: 3500));
        final detaches = mpv.detaches;
        await Future<void>.delayed(const Duration(milliseconds: 1500));
        expect(mpv.detaches, detaches);
        stuck = false;
        await pick(VideoUpscaleModeGlitch.off);
        await settles('/mine.glsl', '1920x1080', 'mediacodec', within: 9);
        runtime.close();
        await player.stream.close();
      });
      BotToast.cleanAll();
      await tester.pumpAndSettle();
    },
  );

  testWidgets(
    'Linux decodes into memory only while a CPU filter needs the frames',
    (tester) async {
      final dir = Directory.systemTemp.createTempSync('video_filter_glitch');
      final oldPaths = PathProviderPlatform.instance;
      PathProviderPlatform.instance = _Paths(dir.path);
      addTearDown(() {
        PathProviderPlatform.instance = oldPaths;
        dir.deleteSync(recursive: true);
      });
      late WidgetRef ref;
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            builder: BotToastInit(),
            home: Consumer(
              builder: (_, value, _) {
                ref = value;
                return const SizedBox();
              },
            ),
          ),
        ),
      );
      await tester.runAsync(() async {
        const off = VideoInterpolationModeGlitch.off;
        const on = VideoInterpolationModeGlitch.framerate;
        await ref.read(videoInterpolationModeProviderGlitch.future);
        Future<void> pick(VideoInterpolationModeGlitch mode) async {
          await ref
              .read(videoInterpolationModeProviderGlitch.notifier)
              .set(mode);
          await Future<void>.delayed(const Duration(milliseconds: 50));
        }

        Future<_LinuxMpv> open(
          String chosen, {
          bool hardware = true,
          bool deband = false,
          VideoPlatformGlitch platform = VideoPlatformGlitch.linux,
        }) async {
          final started = playbackHwdecGlitch(
            chosen,
            hardware,
            filterHwdecGlitch(ref.read, chosen, deband, platform),
          );
          final player = _LinuxPlayer(started);
          final controller = _LinuxController(hardware);
          final runtime = VideoEnhanceRuntimeGlitch(
            ref,
            player,
            controller: controller,
            hwdec: () => chosen,
            copyDecoder: started != chosen,
            cpuDeband: deband,
            platform: platform,
          );
          addTearDown(() async {
            runtime.close();
            controller.rect.dispose();
            await player.stream.close();
          });
          await Future<void>.delayed(const Duration(milliseconds: 50));
          return player.platform;
        }

        final live = await open('auto');
        expect(live.decoders, isEmpty);
        await pick(on);
        expect(live.filters, ['@glitchfi:framerate=fps=48.000']);
        expect(live.values['hwdec'], 'auto-copy');
        await live.fps!('30.000000');
        await Future<void>.delayed(const Duration(milliseconds: 50));
        expect(live.filters, ['@glitchfi:framerate=fps=60.000']);
        expect(live.decoders, ['auto-copy']);
        await pick(off);
        expect(live.filters, isEmpty);
        expect(live.decoders, ['auto-copy', 'auto']);

        await pick(on);
        final next = await open('nvdec');
        expect(next.filters, hasLength(1));
        expect(next.decoders, isEmpty);
        expect(next.values['hwdec'], 'auto-copy');
        final disabled = await open('no');
        final copied = await open('nvdec-copy');
        final both = await open('auto', deband: true);
        await pick(off);
        expect(next.values['hwdec'], 'nvdec');
        expect(disabled.values['hwdec'], 'no');
        expect(disabled.decoders, isEmpty);
        expect(copied.decoders, isEmpty);
        expect(both.filters, isEmpty);
        expect(both.values['hwdec'], 'auto-copy');
        expect(both.decoders, isEmpty);

        final refused = await open('auto')
          ..refuse = true;
        await pick(on);
        expect(refused.values['hwdec'], 'auto');
        await pick(off);
        final software = await open('auto', hardware: false, deband: true);
        expect(software.decoders, isEmpty);
        expect(software.values['hwdec'], 'auto');
        final windows = await open(
          'auto',
          deband: true,
          platform: VideoPlatformGlitch.windows,
        );
        expect(windows.values['hwdec'], 'auto');
      });
      BotToast.cleanAll();
      await tester.pumpAndSettle();
    },
  );

  test('only errors that quote a whole active pass count as its failure', () {
    final dir = Directory.systemTemp.createTempSync('video_shader_glitch');
    addTearDown(() => dir.deleteSync(recursive: true));
    final own = File('${dir.path}/own.glsl')
      ..writeAsStringSync(
        '// licence\n//!DESC one\n//!HOOK MAIN\nvec4 hook() {\n'
        '  vec4 own = nosuch(1);\n\n  return own;\n}\n'
        '//!DESC two\n//!HOOK MAIN\nvec4 hook() {\n  return two();\n}\n',
      );
    bool failed(List<String> body, {String level = 'error', String? target}) {
      final errors = ShaderErrorGlitch();
      var found = false;
      for (final (i, text) in [
        '#version 320 es',
        ...body,
        'void main() {}',
      ].indexed) {
        final log = PlayerLog(
          prefix: 'vo/gpu/opengl',
          level: level,
          text: '[${'${i + 1}'.padLeft(3)}] $text',
        );
        found |= errors.matches(log, target ?? own.path);
        errors.matches(
          const PlayerLog(prefix: 'lavf', level: 'error', text: 'other'),
          own.path,
        );
      }
      return found;
    }

    const one = [
      'vec4 hook() {',
      '  vec4 own = nosuch(1);',
      '',
      'return own;',
      '}',
    ];
    expect(failed(one), isTrue);
    expect(failed(['vec4 hook() {', 'return two();', '}']), isTrue);
    expect(failed(one, level: 'v'), isFalse);
    expect(failed(one, target: ''), isFalse);
    expect(
      failed(['vec4 hook() {', 'user();', '  vec4 own = nosuch(1);', '}']),
      isFalse,
    );
  });
}
