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
  anime4kRestore('Anime4K Restore'),
  animeAFast('Anime4K: Mode A (Fast)'),
  animeBFast('Anime4K: Mode B (Fast)'),
  animeCFast('Anime4K: Mode C (Fast)'),
  animeAAFast('Anime4K: Mode A+A (Fast)'),
  animeBBFast('Anime4K: Mode B+B (Fast)'),
  animeCAFast('Anime4K: Mode C+A (Fast)'),
  animeAHQ('Anime4K: Mode A (HQ)'),
  animeBHQ('Anime4K: Mode B (HQ)'),
  animeCHQ('Anime4K: Mode C (HQ)'),
  animeAAHQ('Anime4K: Mode A+A (HQ)'),
  animeBBHQ('Anime4K: Mode B+B (HQ)'),
  animeCAHQ('Anime4K: Mode C+A (HQ)'),
  luma('Luma Upscaling', planar: true),
  snapdragon('Qualcomm Snapdragon GSR', planar: true),
  nvidia('NVIDIA Image Scaling', planar: true);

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

  static final presets = List<VideoUpscaleModeGlitch>.unmodifiable(
    values.skip(animeAFast.index),
  );
  bool get playerPreset => index >= animeAFast.index;

  static List<VideoUpscaleModeGlitch> choices([
    VideoPlatformGlitch? platform,
  ]) => _onPlatformGlitch(
    values.take(animeAFast.index),
    (mode) => mode.platforms,
    platform,
  );

  static VideoUpscaleModeGlitch? fromLegacy(String name) {
    if (name == 'AMD FSR') return fsr;
    if (name == 'Clear GLSL shaders') return off;
    for (final mode in presets) {
      if (name == mode._title) return mode;
    }
    return null;
  }

  List<String> shaders({required bool mobile}) {
    if (this == anime4kRestore) {
      return [
        'Anime4K_Denoise_Bilateral_Mean.glsl',
        'Anime4K_Restore_CNN_M.glsl',
        ...anime4k.shaders(mobile: mobile),
      ];
    }
    if (!playerPreset) return mobile ? mobileShaders : desktopShaders;
    if (this == luma) return const ['ArtCNN_C4F16.glsl', 'CfL_Prediction.glsl'];
    if (this == snapdragon) return const ['SGSR.glsl'];
    if (this == nvidia) return const ['NVScaler.glsl'];
    final hq = index >= animeAHQ.index;
    final large = hq ? 'VL' : 'M';
    final small = hq ? 'M' : 'S';
    final denoise =
        this == animeCFast ||
        this == animeCHQ ||
        this == animeCAFast ||
        this == animeCAHQ;
    final soft =
        this == animeBFast ||
        this == animeBHQ ||
        this == animeBBFast ||
        this == animeBBHQ;
    final restore = soft ? 'Anime4K_Restore_CNN_Soft' : 'Anime4K_Restore_CNN';
    return [
      'Anime4K_Clamp_Highlights.glsl',
      if (denoise)
        'Anime4K_Upscale_Denoise_CNN_x2_$large.glsl'
      else ...[
        '${restore}_$large.glsl',
        'Anime4K_Upscale_CNN_x2_$large.glsl',
      ],
      if (this == animeAAFast || this == animeAAHQ) '${restore}_$small.glsl',
      'Anime4K_AutoDownscalePre_x2.glsl',
      'Anime4K_AutoDownscalePre_x4.glsl',
      if (this == animeBBFast ||
          this == animeBBHQ ||
          this == animeCAFast ||
          this == animeCAHQ)
        '${restore}_$small.glsl',
      'Anime4K_Upscale_CNN_x2_$small.glsl',
    ];
  }
}

List<T> _onPlatformGlitch<T>(
  Iterable<T> values,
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
          .whenData(
            (mode) => choices.contains(mode) || mode.playerPreset
                ? mode
                : choices.first,
          );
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
      if (file == VideoUpscaleModeGlitch.file) {
        final legacy = VideoUpscaleModeGlitch.fromLegacy(name);
        if (legacy != null && legacy is T) return legacy as T;
      }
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
