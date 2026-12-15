import 'dart:io';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/glitch/modules/anime/video_enhance_glitch.dart';
import 'package:media_kit/media_kit.dart';

void main() {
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
      expect(
        shaderOutputSizeGlitch(
          const VideoParams(dw: 3840, dh: 2160, rotate: 0),
          on: true,
        ),
        isNull,
      );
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
    ]);
    expect(VideoUpscaleModeGlitch.choices(VideoPlatformGlitch.android), [
      VideoUpscaleModeGlitch.off,
      VideoUpscaleModeGlitch.anime4k,
      VideoUpscaleModeGlitch.fsr,
      VideoUpscaleModeGlitch.artcnn,
    ]);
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
}
