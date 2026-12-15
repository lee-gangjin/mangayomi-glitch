import 'package:mangayomi/glitch/utils/locale_glitch.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:mangayomi/glitch/providers/video_enhance_glitch.dart';
export 'package:mangayomi/glitch/providers/video_enhance_glitch.dart';

import 'dart:async';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
// ignore: implementation_imports
import 'package:media_kit_video/src/video_controller/android_video_controller/android_video_controller.dart';
import 'package:path_provider/path_provider.dart';
import 'package:mangayomi/glitch/utils/toast_glitch.dart';

class VideoStatsGlitch {
  const VideoStatsGlitch({
    required this.sourceFps,
    required this.shownFps,
    required this.width,
    required this.height,
    required this.outputWidth,
    required this.outputHeight,
    required this.upscale,
    required this.interpolation,
  });

  final double sourceFps;
  final double shownFps;
  final int width;
  final int height;
  final int outputWidth;
  final int outputHeight;

  final String upscale;

  final String interpolation;

  static String _fps(double v) => v <= 0
      ? '-'
      : (v == v.roundToDouble() ? '${v.round()}' : v.toStringAsFixed(2));

  List<String> lines(bool ko) {
    final off = ko ? '꺼짐' : 'off';
    final fps = shownFps > 0 && (shownFps - sourceFps).abs() > 0.5
        ? '${_fps(sourceFps)} → ${_fps(shownFps)}'
        : _fps(sourceFps);
    final size =
        outputWidth > 0 && (outputWidth != width || outputHeight != height)
        ? '$width×$height → $outputWidth×$outputHeight'
        : '$width×$height';
    return [
      '${ko ? '프레임' : 'fps'} $fps',
      '${ko ? '해상도' : 'size'} $size',
      '${ko ? '업스케일' : 'upscale'} ${upscale.isEmpty ? off : upscale}',
      if (VideoInterpolationModeGlitch.choices().length > 1)
        '${ko ? '보간' : 'interp'} ${interpolation.isEmpty ? off : interpolation}',
    ];
  }
}

const frameDoublerLabelGlitch = '@glitchfi';
String frameDoublerFilterGlitch(
  VideoInterpolationModeGlitch mode,
  double sourceFps,
) => '$frameDoublerLabelGlitch:${mode.filter!(sourceFps)}';

const frameDoublerWatchGlitch = Duration(seconds: 4);
bool frameDoublerOverloadedGlitch(double dropped, double sourceFps) =>
    sourceFps > 0 && dropped >= sourceFps * frameDoublerWatchGlitch.inSeconds;

(int, int)? shaderOutputSizeGlitch(VideoParams params, {required bool on}) {
  final turned = params.rotate == 90 || params.rotate == 270;
  final w = (turned ? params.dh : params.dw) ?? 0;
  final h = (turned ? params.dw : params.dh) ?? 0;
  return on && w > 0 && h > 0 && w <= 2048 && h <= 2048 ? (w * 2, h * 2) : null;
}

(int, int)? androidSurfaceSizeGlitch(
  VideoParams params,
  Rect? surface, {
  required bool on,
}) {
  final twice = shaderOutputSizeGlitch(params, on: true);
  if (twice == null || surface == null || surface.width <= 1) return null;
  final w = on ? twice.$1 : twice.$1 ~/ 2;
  final h = on ? twice.$2 : twice.$2 ~/ 2;
  return surface.width.toInt() == w && surface.height.toInt() == h
      ? null
      : (w, h);
}

const ownShadersGlitch = ['ArtCNN_C4F16_v1.1.0.glsl'];

String lumaShaderGlitch(String source) {
  const four = '//!COMPONENTS 4';
  final last = source.lastIndexOf(four);
  return last < 0
      ? source
      : source.replaceRange(last, last + four.length, '//!COMPONENTS 1');
}

bool sameShaderListGlitch(String a, String b) {
  List<String> items(String v) => v
      .split(RegExp(r'[:;,]'))
      .map((e) => e.trim().replaceAll('"', '').replaceAll("'", ''))
      .where((e) => e.isNotEmpty)
      .toList();
  final x = items(a);
  final y = items(b);
  if (x.length != y.length) return false;
  for (var i = 0; i < x.length; i++) {
    if (x[i] != y[i]) return false;
  }
  return true;
}

class VideoEnhanceRuntimeGlitch {
  VideoEnhanceRuntimeGlitch(
    this.ref,
    this.player, {
    this.controller,
    int? sourceId,
  }) {
    for (final option in VideoEnhanceGlitch.values) {
      _subs.add(
        ref.listenManual(videoEnhanceProviderGlitch(option), (_, next) {
          final value = next.asData?.value;
          if (value != null && value != _wanted[option]) {
            _wanted[option] = value;
            apply();
          }
        }, fireImmediately: true),
      );
    }
    _interpolationSub = ref.listenManual(videoInterpolationModeProviderGlitch, (
      _,
      AsyncValue<VideoInterpolationModeGlitch> next,
    ) {
      final value = next.asData?.value;
      if (value != null && value != _interpolation) {
        _interpolation = value;
        apply();
      }
    }, fireImmediately: true);
    _modeSub = ref.listenManual(effectiveVideoUpscaleProviderGlitch(sourceId), (
      _,
      AsyncValue<VideoUpscaleModeGlitch> next,
    ) {
      final value = next.asData?.value;
      if (value != null && value != _mode) {
        _mode = value;
        apply();
      }
    }, fireImmediately: true);
    _paramsSub = player.stream.videoParams.listen((_) => _syncSize());
    if (Platform.isAndroid) controller?.rect.addListener(_syncSize);
  }

  static const channel = MethodChannel('com.alexmercerind/media_kit_video');

  final WidgetRef ref;
  final Player player;

  final VideoController? controller;
  final _subs = <ProviderSubscription<AsyncValue<bool>>>[];
  ProviderSubscription<AsyncValue<VideoInterpolationModeGlitch>>?
  _interpolationSub;
  ProviderSubscription<AsyncValue<VideoUpscaleModeGlitch>>? _modeSub;
  final _wanted = <VideoEnhanceGlitch, bool>{};
  VideoInterpolationModeGlitch _interpolation =
      VideoInterpolationModeGlitch.off;
  VideoUpscaleModeGlitch _mode = VideoUpscaleModeGlitch.off;
  Future<void> _chain = Future.value();
  final stats = ValueNotifier<VideoStatsGlitch?>(null);
  Timer? _statsTimer;

  String _nativeUpscale = '';
  bool _shaderLocked = false;
  bool _observing = false;
  String _savedShaders = '';
  String _lockedShaders = '';
  double _fps = 0;

  NativePlayer get _native => player.platform as NativePlayer;
  bool get _apple => isApple;

  bool get _mobile => Platform.isAndroid || Platform.isIOS;
  bool _applyQueued = false;
  StreamSubscription<VideoParams>? _paramsSub;
  bool _closed = false;
  bool _hardware = false;
  VideoUpscaleModeGlitch? _warned;

  Future<void> _syncSize() async {
    final size = shaderOutputSizeGlitch(
      player.state.videoParams,
      on: _lockedShaders.isNotEmpty,
    );
    try {
      if (Platform.isAndroid) return await _syncAndroidSize();
      await controller?.setSize(width: size?.$1, height: size?.$2);
    } catch (_) {}
  }

  AndroidVideoController? _android;

  Future<void> _syncAndroidSize() async {
    final platform = await controller?.platform.future;
    if (platform is! AndroidVideoController || _closed) return;
    _android = platform;
    final params = player.state.videoParams;
    final rect = platform.rect.value;
    final on =
        shaderOutputSizeGlitch(params, on: _lockedShaders.isNotEmpty) != null;
    if (on &&
        (rect?.width ?? 0) > 1 &&
        platform.videoParamsSubscription?.isPaused == false) {
      platform.videoParamsSubscription?.pause();
    }
    final size = androidSurfaceSizeGlitch(params, rect, on: on);
    if (size != null) {
      final handle = '${await _native.handle}';
      await platform.lock.synchronized(() async {
        await platform.setProperty('vo', 'null');
        await channel.invokeMethod('VideoOutputManager.SetSurfaceSize', {
          'handle': handle,
          'width': '${size.$1}',
          'height': '${size.$2}',
        });
      });
    }
    if (!on && platform.videoParamsSubscription?.isPaused == true) {
      platform.videoParamsSubscription?.resume();
    }
  }

  Future<void> _warnInactiveUpscale(VideoUpscaleModeGlitch mode) async {
    await controller?.waitUntilFirstFrameRendered;
    for (var i = 0; i < 10 && !_closed && _mode == mode; i++) {
      final status = await _status();
      if (status['width'] != null) {
        if (status['upscale'] != mode.native) {
          botToast(
            _ko
                ? '이 영상에는 ${mode.title(_ko)}를 적용할 수 없습니다.'
                : '${mode.title(_ko)} cannot be applied to this video.',
            second: 5,
          );
        }
        return;
      }
      await Future<void>.delayed(const Duration(seconds: 1));
    }
  }

  void apply() {
    if (!_applyQueued) {
      _applyQueued = true;
      _chain = _chain.catchError((_) {}).then((_) {
        _applyQueued = false;
        return _apply();
      });
    }
    final overlay = _wanted[VideoEnhanceGlitch.overlay] ?? false;
    if (overlay && _statsTimer == null) {
      _statsTimer = Timer.periodic(const Duration(seconds: 1), (_) => _poll());
      _poll();
    } else if (!overlay) {
      _statsTimer?.cancel();
      _statsTimer = null;
      stats.value = null;
    }
  }

  Future<void> _poll() async {
    try {
      Future<double> number(String name) async =>
          double.tryParse(await _native.getProperty(name)) ?? 0;
      final sourceFps = await number('container-fps');
      final vfFps = await number('estimated-vf-fps');
      final doublerListed = (await _native.getProperty('vf'))
          .contains('glitchfi');
      final mpvInterpolating =
          doublerListed && sourceFps > 0 && vfFps > sourceFps * 1.5;
      final shadersNow = await _native.getProperty('glsl-shaders');
      final width = (await number('video-params/w')).toInt();
      final height = (await number('video-params/h')).toInt();
      final interpolation = _interpolation;
      var outputWidth = 0;
      var outputHeight = 0;
      var scale = 1.0;
      var presentedFps = 0.0;
      var upscaledFps = 0.0;
      var renderedFps = 0.0;
      if (_apple) {
        final status = await _status();
        outputWidth = (status['outputWidth'] as num?)?.toInt() ?? 0;
        outputHeight = (status['outputHeight'] as num?)?.toInt() ?? 0;
        scale = (status['scale'] as num?)?.toDouble() ?? 1.0;
        presentedFps = (status['presentedFps'] as num?)?.toDouble() ?? 0;
        upscaledFps = (status['upscaledFps'] as num?)?.toDouble() ?? 0;
        renderedFps = (status['renderedFps'] as num?)?.toDouble() ?? 0;
      }
      final vtUp = _nativeUpscale.isNotEmpty && scale > 1.0 && upscaledFps >= 1;
      final shaderWanted =
          _mode.native.isEmpty && _mode != VideoUpscaleModeGlitch.off;
      final target = controller?.rect.value;
      final shaderUp =
          shaderWanted &&
          _lockedShaders.isNotEmpty &&
          sameShaderListGlitch(shadersNow, _lockedShaders) &&
          target != null &&
          target.width * target.height >= width * height * 1.69;
      final ko = _ko;
      final inactive = ko ? ' (미적용)' : ' (inactive)';
      stats.value = VideoStatsGlitch(
        sourceFps: sourceFps,
        shownFps: presentedFps > 0
            ? presentedFps
            : renderedFps > 0
            ? renderedFps
            : mpvInterpolating
            ? vfFps
            : sourceFps,
        width: width,
        height: height,
        outputWidth: vtUp ? outputWidth : (shaderUp ? target.width.toInt() : 0),
        outputHeight: vtUp
            ? outputHeight
            : (shaderUp ? target.height.toInt() : 0),
        upscale: vtUp
            ? '${_mode.title(ko)} ${scale.toStringAsFixed(scale == scale.roundToDouble() ? 0 : 1)}x'
            : shaderUp
            ? _chainLabel(_mode)
            : _mode == VideoUpscaleModeGlitch.off
            ? ''
            : '${_mode.title(ko)}$inactive',
        interpolation: mpvInterpolating
            ? interpolation.title(ko)
            : interpolation == VideoInterpolationModeGlitch.off
            ? ''
            : '${interpolation.title(ko)}$inactive',
      );
    } catch (_) {}
  }

  Future<Map<String, dynamic>> _status() async {
    try {
      final handle = await _native.handle;
      return await channel.invokeMapMethod<String, dynamic>(
            'VideoOutputManager.GetFrameProcessingStatusGlitch',
            {'handle': '$handle'},
          ) ??
          {};
    } on MissingPluginException {
      return {};
    } on PlatformException {
      return {};
    }
  }

  bool get _ko => appKoGlitch;

  void _unavailable(String title) => botToast(
    _ko
        ? '이 기기에서는 $title를 쓸 수 없습니다.'
        : '$title is not available on this device.',
    second: 5,
  );

  Future<void> _apply() async {
    final interpolation = _interpolation;
    final mode = _mode;
    try {
      if (_apple) {
        await controller?.platform.future;
        _nativeUpscale = await _setNative(mode.native);
        if (_nativeUpscale.isNotEmpty && _warned != mode) {
          _warned = mode;
          unawaited(_warnInactiveUpscale(mode));
        }
      }
      _mpvInterpolation = interpolation.filter != null;
      unawaited(_syncDoubler());
      if (_mpvInterpolation) await _observeFps();
      await _applyShaders(mode);
    } catch (error) {
      if (interpolation != VideoInterpolationModeGlitch.off ||
          mode != VideoUpscaleModeGlitch.off) {
        botToast(
          _ko ? '영상 향상 설정을 적용하지 못했습니다.' : 'Could not apply video enhancement.',
          second: 4,
        );
      }
    }
  }

  Future<void> _applyShaders(VideoUpscaleModeGlitch mode) async {
    final on = mode != VideoUpscaleModeGlitch.off;
    final output = (await controller?.platform.future)?.configuration;
    _hardware = output?.enableHardwareAcceleration ?? false;
    final next = output?.vo == 'gpu-next';
    final decoded =
        !mode.planar ||
        !Platform.isAndroid ||
        output?.hwdec == planarHwdecGlitch;
    if (on && !_shaderLocked) {
      _savedShaders = await _native.getProperty('glsl-shaders');
      _shaderLocked = true;
      if (!_observing) {
        _observing = true;
        await _native.observeProperty('glsl-shaders', (value) async {
          if (_shaderLocked && !sameShaderListGlitch(value, _lockedShaders)) {
            try {
              await _native.setProperty(
                'glsl-shaders',
                _lockedShaders,
                waitForInitialization: false,
              );
            } catch (_) {}
          }
        });
      }
    }
    if (on) {
      _lockedShaders = mode.native.isNotEmpty || !_hardware || !decoded
          ? ''
          : await _shaderChain(mode, next);
      if (mode.native.isNotEmpty
          ? _nativeUpscale.isEmpty
          : _lockedShaders.isEmpty) {
        if (mode.native.isNotEmpty) {
          _unavailable(mode.title(_ko));
        } else if (!_hardware || !decoded) {
          botToast(
            !_hardware && (Platform.isAndroid || Platform.isWindows)
                ? _ko
                      ? '${mode.title(_ko)}는 하드웨어 가속을 켜야 적용됩니다.'
                      : '${mode.title(_ko)} needs hardware acceleration.'
                : _ko
                ? '${mode.title(_ko)}는 영상을 다시 열면 적용됩니다.'
                : '${mode.title(_ko)} applies after the video is reopened.',
            second: 5,
          );
        } else {
          botToast(
            _ko
                ? '${mode.title(_ko)} 셰이더 파일을 준비하지 못했습니다.'
                : 'Could not prepare the ${mode.title(_ko)} shader files.',
            second: 5,
          );
        }
      }
      await _native.setProperty('glsl-shaders', _lockedShaders);
    } else if (_shaderLocked) {
      _shaderLocked = false;
      _lockedShaders = '';
      await _native.setProperty('glsl-shaders', _savedShaders);
    }
    await _syncSize();
  }

  static final _shaderDirs = <bool, Future<Directory>>{};

  static Future<Directory> _extractShaders(bool placebo) async {
    final dir = Directory(
      '${(await getApplicationSupportDirectory()).path}/glitch_shaders${placebo ? '_placebo' : ''}',
    );
    await dir.create(recursive: true);
    final bytes = await rootBundle.load('assets/mangayomi_mpv.zip');
    for (final file
        in ZipDecoder().decodeBytes(bytes.buffer.asUint8List()).files) {
      if (!file.isFile ||
          !file.name.startsWith('shaders/') ||
          !file.name.endsWith('.glsl')) {
        continue;
      }
      final target = File('${dir.path}/${file.name.substring(8)}');
      if (target.existsSync()) continue;
      await target.writeAsBytes(file.content as List<int>);
    }
    for (final name in ownShadersGlitch) {
      final source = await rootBundle.loadString(
        'assets/video_shaders_glitch/$name',
      );
      await File('${dir.path}/$name')
          .writeAsString(placebo ? source : lumaShaderGlitch(source));
    }
    return dir;
  }

  Future<String> _shaderChain(VideoUpscaleModeGlitch mode, bool placebo) async {
    final names = mode.shaders(mobile: _mobile);
    if (names.isEmpty) return '';
    final Directory dir;
    try {
      dir = await (_shaderDirs[placebo] ??= _extractShaders(placebo));
    } catch (_) {
      _shaderDirs.remove(placebo);
      return '';
    }
    final files = names.map((name) => File('${dir.path}/$name')).toList();
    if (files.any((f) => !f.existsSync())) return '';
    return files.map((f) => f.path).join(Platform.isWindows ? ';' : ':');
  }

  bool _mpvInterpolation = false;
  bool _observingFps = false;

  String _chainLabel(VideoUpscaleModeGlitch mode) {
    final names = mode.shaders(mobile: _mobile);
    return names.isEmpty
        ? mode.title(_ko)
        : names.first.replaceAll('.glsl', '');
  }

  bool _doublerAdded = false;
  String _doublerSpec = '';
  VideoInterpolationModeGlitch? _doublerRefused;
  Future<void> _doublerChain = Future.value();

  Future<void> _syncDoubler() => _doublerChain = _doublerChain
      .catchError((_) {})
      .then((_) => _applyMpvInterpolation());

  Future<void> _applyMpvInterpolation() async {
    final mode = _interpolation;
    final wanted = _mpvInterpolation && _fps > 0 && mode.filter != null;
    final spec = wanted ? frameDoublerFilterGlitch(mode, _fps) : '';
    if (_doublerAdded && _doublerSpec != spec) {
      try {
        await _native.command([
          'vf',
          'remove',
          frameDoublerLabelGlitch,
        ], waitForInitialization: false);
      } catch (_) {}
      _doublerAdded = false;
    }
    if (!wanted || _doublerAdded) return;
    await (controller?.waitUntilFirstFrameRendered ?? Future.value());
    if (_closed || mode != _interpolation || !_mpvInterpolation) return;
    try {
      await _native.command(['vf', 'add', spec], waitForInitialization: false);
      _doublerAdded = true;
      _doublerSpec = spec;
      _doublerDrops = await _drops();
      _doublerWatch ??= Timer.periodic(
        frameDoublerWatchGlitch,
        (_) => _watchDoubler(),
      );
    } catch (_) {
      if (_doublerRefused != mode) _unavailable(mode.title(_ko));
      _doublerRefused = mode;
    }
  }

  Timer? _doublerWatch;
  double _doublerDrops = 0;

  Future<double> _drops() async =>
      double.tryParse(await _native.getProperty('frame-drop-count')) ?? 0;

  Future<void> _watchDoubler() async {
    if (_closed || !_doublerAdded) return;
    try {
      final drops = await _drops();
      final dropped = drops - _doublerDrops;
      _doublerDrops = drops;
      if (!frameDoublerOverloadedGlitch(dropped, _fps)) return;
      _mpvInterpolation = false;
      await _syncDoubler();
    } catch (_) {}
  }

  Future<void> _observeFps() async {
    if (_observingFps) return;
    _observingFps = true;
    await _native.observeProperty('container-fps', (value) async {
      _fps = double.tryParse(value) ?? 0;
      if (_mpvInterpolation) unawaited(Future(_syncDoubler));
    });
  }

  Future<String> _setNative(String upscale) async {
    try {
      final handle = await _native.handle;
      final result = await channel.invokeMapMethod<String, dynamic>(
        'VideoOutputManager.SetFrameProcessingGlitch',
        {'handle': '$handle', 'upscale': upscale},
      );
      final active = result?['upscale'];
      return active is String ? active : '';
    } on MissingPluginException {
      return '';
    } on PlatformException {
      return '';
    }
  }

  void close() {
    _closed = true;
    controller?.rect.removeListener(_syncSize);
    if (_android?.videoParamsSubscription?.isPaused == true) {
      unawaited(_android?.videoParamsSubscription?.cancel());
    }
    _paramsSub?.cancel();
    for (final sub in _subs) {
      sub.close();
    }
    _subs.clear();
    _interpolationSub?.close();
    _interpolationSub = null;
    _modeSub?.close();
    _modeSub = null;
    _statsTimer?.cancel();
    _statsTimer = null;
    _doublerWatch?.cancel();
    stats.dispose();
  }
}
