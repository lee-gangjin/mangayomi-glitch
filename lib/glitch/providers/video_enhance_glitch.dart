import 'dart:io';

import 'package:mangayomi/utils/platform_utils.dart';
import 'package:mangayomi/glitch/services/file_setting_glitch.dart';
import 'package:mangayomi/glitch/services/atomic_json_glitch.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:path_provider/path_provider.dart';
import 'package:mangayomi/glitch/services/extension_upscale_glitch.dart';
import 'package:mangayomi/glitch/services/upscale/upscale_choice_glitch.dart';
export 'package:mangayomi/glitch/services/upscale/upscale_choice_glitch.dart';

enum VideoEnhanceGlitch {
  overlay('glitch_video_overlay');

  const VideoEnhanceGlitch(this.file);
  final String file;

  String title(bool ko) => switch (this) {
    overlay => ko ? '오버레이 통계' : 'Overlay stats',
  };
}

enum VideoPlatformGlitch {
  apple,
  windows,
  linux,
  android;

  static VideoPlatformGlitch get current => isApple
      ? apple
      : Platform.isWindows
      ? windows
      : Platform.isAndroid
      ? android
      : linux;
}

String _vtInterpolateFilterGlitch(double sourceFps) => 'vt_interpolate';
String _framerateFilterGlitch(double sourceFps) =>
    'framerate=fps=${(sourceFps * 2).toStringAsFixed(3)}';

enum VideoInterpolationModeGlitch implements UpscaleChoiceGlitch {
  off(''),
  vtFrameInterpolation(
    'VTFrameInterpolation',
    filter: _vtInterpolateFilterGlitch,
    platforms: [VideoPlatformGlitch.apple],
  ),
  framerate(
    'FFmpeg framerate',
    filter: _framerateFilterGlitch,
    platforms: [VideoPlatformGlitch.windows, VideoPlatformGlitch.linux],
  );

  const VideoInterpolationModeGlitch(
    this._title, {
    this.filter,
    this.platforms,
  });
  final String _title;
  final String Function(double sourceFps)? filter;
  final List<VideoPlatformGlitch>? platforms;

  static const file = 'glitch_frame_interpolation_mode';

  @override
  String title(bool ko) => this == off ? upscaleOffTitleGlitch(ko) : _title;

  static List<VideoInterpolationModeGlitch> choices([
    VideoPlatformGlitch? platform,
  ]) => _onPlatformGlitch(values, (mode) => mode.platforms, platform);
}

enum VideoUpscaleModeGlitch implements UpscaleChoiceGlitch {
  off(''),
  videoToolbox(
    'VTSuperResolution',
    native: 'vt',
    platforms: [VideoPlatformGlitch.apple],
  ),
  metalFx(
    'MTLFXSpatialScaler',
    native: 'metalfx',
    platforms: [VideoPlatformGlitch.apple],
  ),
  anime4k(
    'Anime4K',
    mobileShaders: [
      'Anime4K_Clamp_Highlights.glsl',
      'Anime4K_Upscale_CNN_x2_M.glsl',
      'Anime4K_AutoDownscalePre_x2.glsl',
      'Anime4K_AutoDownscalePre_x4.glsl',
      'Anime4K_Upscale_CNN_x2_S.glsl',
    ],
    desktopShaders: [
      'Anime4K_Clamp_Highlights.glsl',
      'Anime4K_Upscale_CNN_x2_VL.glsl',
      'Anime4K_AutoDownscalePre_x2.glsl',
      'Anime4K_AutoDownscalePre_x4.glsl',
      'Anime4K_Upscale_CNN_x2_M.glsl',
    ],
  ),
  fsr(
    'FSR 1',
    planar: true,
    mobileShaders: ['FSR.glsl'],
    desktopShaders: ['FSR.glsl'],
  ),
  artcnn(
    'ArtCNN',
    planar: true,
    mobileShaders: ['ArtCNN_C4F16_v1.1.0.glsl'],
    desktopShaders: ['ArtCNN_C4F16_v1.1.0.glsl'],
  ),
  anime4kRestore('Anime4K Restore');

  const VideoUpscaleModeGlitch(
    this._title, {
    this.native = '',
    this.platforms,
    this.mobileShaders = const [],
    this.desktopShaders = const [],
    this.planar = false,
  });
  final String _title;
  final String native;
  final List<VideoPlatformGlitch>? platforms;
  final List<String> mobileShaders;
  final List<String> desktopShaders;
  final bool planar;

  static const file = 'glitch_video_upscale_mode';

  @override
  String title(bool ko) => switch (this) {
    off => upscaleOffTitleGlitch(ko),
    anime4kRestore => ko ? 'Anime4K 복원' : _title,
    _ => _title,
  };

  static List<VideoUpscaleModeGlitch> choices([
    VideoPlatformGlitch? platform,
  ]) => _onPlatformGlitch(values, (mode) => mode.platforms, platform);

  List<String> shaders({required bool mobile}) => this == anime4kRestore
      ? [
          'Anime4K_Denoise_Bilateral_Mean.glsl',
          'Anime4K_Restore_CNN_M.glsl',
          ...anime4k.shaders(mobile: mobile),
        ]
      : mobile
      ? mobileShaders
      : desktopShaders;
}

List<T> _onPlatformGlitch<T>(
  List<T> values,
  List<VideoPlatformGlitch>? Function(T mode) platforms,
  VideoPlatformGlitch? platform,
) {
  final p = platform ?? VideoPlatformGlitch.current;
  return [
    for (final mode in values)
      if (platforms(mode)?.contains(p) ?? true) mode,
  ];
}

final videoUpscaleChoicesProviderGlitch = Provider(
  (ref) => VideoUpscaleModeGlitch.choices(),
);

final videoEnhanceProviderGlitch =
    AsyncNotifierProvider.family<
      VideoEnhanceSettingGlitch,
      bool,
      VideoEnhanceGlitch
    >(VideoEnhanceSettingGlitch.new);

final videoInterpolationModeProviderGlitch =
    AsyncNotifierProvider<
      VideoModeSettingGlitch<VideoInterpolationModeGlitch>,
      VideoInterpolationModeGlitch
    >(
      () => VideoModeSettingGlitch(
        VideoInterpolationModeGlitch.file,
        VideoInterpolationModeGlitch.choices(),
      ),
    );

final videoUpscaleModeProviderGlitch =
    AsyncNotifierProvider<
      VideoModeSettingGlitch<VideoUpscaleModeGlitch>,
      VideoUpscaleModeGlitch
    >(
      () => VideoModeSettingGlitch(
        VideoUpscaleModeGlitch.file,
        VideoUpscaleModeGlitch.values,
      ),
    );

final extensionVideoUpscaleProviderGlitch =
    AsyncNotifierProvider<
      ExtensionUpscaleSettingGlitch<VideoUpscaleModeGlitch>,
      Map<int, VideoUpscaleModeGlitch>
    >(
      () => ExtensionUpscaleSettingGlitch(
        'glitch_extension_video_upscale.json',
        VideoUpscaleModeGlitch.values,
      ),
    );

final effectiveVideoUpscaleProviderGlitch =
    Provider.family<AsyncValue<VideoUpscaleModeGlitch>, int?>((ref, sourceId) {
      final choices = ref.watch(videoUpscaleChoicesProviderGlitch);
      final fallback = ref
          .watch(videoUpscaleModeProviderGlitch)
          .whenData((mode) => choices.contains(mode) ? mode : choices.first);
      if (sourceId == null) return fallback;
      return ref
          .watch(extensionVideoUpscaleProviderGlitch)
          .when(
            data: (modes) {
              final mode = modes[sourceId];
              return mode == null
                  ? fallback
                  : choices.contains(mode)
                  ? AsyncData(mode)
                  : fallback;
            },
            loading: () => const AsyncLoading(),
            error: (error, stack) => AsyncError(error, stack),
          );
    });

bool shaderUpscaleWantedGlitch(
  T Function<T>(ProviderListenable<T>) read,
  int? sourceId, [
  VideoPlatformGlitch? platform,
]) {
  final mode = read(effectiveVideoUpscaleProviderGlitch(sourceId))
      .asData
      ?.value;
  final p = platform ?? VideoPlatformGlitch.current;
  return (p == VideoPlatformGlitch.apple || p == VideoPlatformGlitch.linux) &&
      mode != null &&
      mode != VideoUpscaleModeGlitch.off &&
      mode.native.isEmpty;
}

const planarHwdecGlitch = 'mediacodec-copy';

String playbackHwdecGlitch(String requested, bool hardware, String? override) =>
    hardware && requested != 'no' ? override ?? requested : requested;

String? planarHwdecWantedGlitch(
  T Function<T>(ProviderListenable<T>) read,
  int? sourceId, [
  VideoPlatformGlitch? platform,
]) =>
    (platform ?? VideoPlatformGlitch.current) == VideoPlatformGlitch.android &&
        (read(effectiveVideoUpscaleProviderGlitch(sourceId))
                .asData
                ?.value
                .planar ??
            false)
    ? planarHwdecGlitch
    : null;

const memoryHwdecGlitch = 'auto-copy';

String? filterHwdecGlitch(
  T Function<T>(ProviderListenable<T>) read,
  String requested,
  bool cpuDeband, [
  VideoPlatformGlitch? platform,
]) =>
    (platform ?? VideoPlatformGlitch.current) == VideoPlatformGlitch.linux &&
        !requested.endsWith('-copy') &&
        (cpuDeband ||
            read(videoInterpolationModeProviderGlitch).asData?.value.filter !=
                null)
    ? memoryHwdecGlitch
    : null;

Future<File> _settingFileGlitch(String name) async =>
    File('${(await getApplicationSupportDirectory()).path}/$name');

class VideoEnhanceSettingGlitch extends AsyncNotifier<bool>
    with SerialWritesGlitch<bool> {
  VideoEnhanceSettingGlitch(this.option);
  final VideoEnhanceGlitch option;

  @override
  Future<bool> build() async {
    try {
      return await (await _settingFileGlitch(option.file)).readAsString() ==
          'true';
    } on FileSystemException {
      return false;
    }
  }

  Future<void> set(bool value) => writeGlitch(() async {
    await writeTextFileGlitch(await _settingFileGlitch(option.file), '$value');
    return value;
  });
}

class VideoModeSettingGlitch<T extends Enum> extends AsyncNotifier<T>
    with SerialWritesGlitch<T> {
  VideoModeSettingGlitch(this.file, this.options);
  final String file;
  final List<T> options;

  @override
  Future<T> build() async {
    try {
      final name = await (await _settingFileGlitch(file)).readAsString();
      return options.firstWhere(
        (m) => m.name == name,
        orElse: () => options.first,
      );
    } on FileSystemException {
      return options.first;
    }
  }

  Future<void> set(T value) => writeGlitch(() async {
    await writeTextFileGlitch(await _settingFileGlitch(file), value.name);
    return value;
  });
}
