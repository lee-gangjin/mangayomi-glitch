import 'package:mangayomi/glitch/utils/locale_glitch.dart';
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

(int, int)? _sourceSize(VideoParams params) {
  final turned = params.rotate == 90 || params.rotate == 270;
  final w = (turned ? params.dh : params.dw) ?? 0;
  final h = (turned ? params.dw : params.dh) ?? 0;
  return w > 0 && h > 0 ? (w, h) : null;
}

(int, int)? shaderOutputSizeGlitch(VideoParams params, {required bool on}) {
  final size = _sourceSize(params);
  return on && size != null && size.$1 <= 2048 && size.$2 <= 2048
      ? (size.$1 * 2, size.$2 * 2)
      : null;
}

(int, int)? androidSurfaceSizeGlitch(
  VideoParams params,
  Rect? surface, {
  required bool on,
}) {
  if (surface == null || surface.width <= 1) return null;
  final size = on
      ? shaderOutputSizeGlitch(params, on: true)
      : _sourceSize(params);
  if (size == null || (surface.width == size.$1 && surface.height == size.$2)) {
    return null;
  }
  return size;
}

bool planarVideoGlitch(String? pixelFormat) {
  if (pixelFormat == null || pixelFormat.isEmpty) return true;
  return pixelFormat == 'mediacodec' ||
      pixelFormat.startsWith('yuv') ||
      pixelFormat.startsWith('nv') ||
      pixelFormat.startsWith('p01') ||
      pixelFormat.startsWith('gray');
}

Future<void> syncAndroidSurfaceGlitch(
  AndroidVideoController platform,
  VideoParams params, {
  required bool on,
  required bool Function() current,
}) async {
  var restoreOutput = false;
  var resume = false;
  try {
    final handle = await platform.platform.handle;
    await platform.lock.synchronized(() async {
      if (!current()) return;
      resume = !on;
      final rect = platform.rect.value;
      if (rect == null || rect.width <= 1 || _sourceSize(params) == null) {
        return;
      }
      if (on && platform.videoParamsSubscription?.isPaused == false) {
        platform.videoParamsSubscription?.pause();
      }
      final size = androidSurfaceSizeGlitch(params, rect, on: on);
      if (size == null) return;
      restoreOutput = true;
      await platform.setProperty('vo', 'null');
      if (await platform.platform.getProperty('vo') != 'null') {
        throw StateError('Android video output is still attached');
      }
      await VideoEnhanceRuntimeGlitch.channel.invokeMethod(
        'VideoOutputManager.SetSurfaceSize',
        {'handle': '$handle', 'width': '${size.$1}', 'height': '${size.$2}'},
      );
      bool resized() =>
          platform.rect.value?.width == size.$1 &&
          platform.rect.value?.height == size.$2;
      if (!resized()) {
        final done = Completer<void>();
        void check() {
          if (resized() && !done.isCompleted) done.complete();
        }

        platform.rect.addListener(check);
        try {
          await done.future.timeout(const Duration(seconds: 1));
        } finally {
          platform.rect.removeListener(check);
        }
      }
    });
    if (current()) {
      await platform.lock.synchronized(() async {
        if (!current() || _sourceSize(params) == null) return;
        final rect = platform.rect.value;
        if (rect == null || rect.width <= 1) return;
        final native = platform.platform;
        if (androidSurfaceSizeGlitch(params, rect, on: on) != null ||
            await native.getProperty('android-surface-size') !=
                '${rect.width.toInt()}x${rect.height.toInt()}' ||
            await native.getProperty('vo') != platform.configuration.vo) {
          restoreOutput = true;
          throw StateError('Android video output did not resume');
        }
      });
    }
  } catch (_) {
    resume = true;
    if (restoreOutput) await platform.widListener(switching: true);
    rethrow;
  } finally {
    if (resume && platform.videoParamsSubscription?.isPaused == true) {
      platform.videoParamsSubscription?.resume();
    }
  }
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

class DecoderOverrideGlitch {
  DecoderOverrideGlitch(
    this.chosen, {
    this.active = false,
    this.override = planarHwdecGlitch,
  });
  final String Function() chosen;
  final String override;
  bool active;

  Future<void> set(NativePlayer native, {required bool copy}) async {
    if (!copy && !active) return;
    final before = await native.getProperty('hwdec');
    if (copy ? before == 'no' : before != override) {
      active = false;
      return;
    }
    final desired = copy ? override : chosen();
    if (copy && before != desired) active = true;
    if (before != desired) {
      await native.setProperty('hwdec', desired);
      if (await native.getProperty('hwdec') != desired) {
        throw StateError('mpv did not apply hwdec');
      }
    }
    if (!copy) active = false;
  }
}

List<String> _shaderPassesGlitch(Iterable<String> lines) {
  final passes = <String>[];
  var body = '';
  var directive = false;
  for (final line in lines.map((e) => e.trim()).where((e) => e.isNotEmpty)) {
    if (line.startsWith('//!')) {
      if (!directive && passes.isNotEmpty) passes.last = body;
      if (!directive) passes.add('');
      body = '';
      directive = true;
    } else {
      body += '\n$line';
      directive = false;
    }
  }
  if (passes.isNotEmpty) passes.last = body;
  return passes.where((e) => e.isNotEmpty).toList();
}

class ShaderErrorGlitch {
  String _source = '';
  String _target = '';
  List<String> _passes = const [];

  bool matches(PlayerLog log, String target) {
    final line = log.level == 'error'
        ? RegExp(r'^\[ *(\d+)\](.*)$').firstMatch(log.text)
        : null;
    if (line == null || target.isEmpty) return false;
    if (line[1] == '1') _source = '';
    final text = line[2]!.trim();
    if (text.isEmpty) return false;
    _source += '\n$text';
    if (_target != target) {
      _target = target;
      _passes = [
        for (final path in target.split(Platform.isWindows ? ';' : ':'))
          ..._shaderPassesGlitch(File(path).readAsLinesSync()),
      ];
    }
    return _passes.any(_source.endsWith);
  }
}

class ShaderOverrideGlitch {
  String? _saved;
  bool _checked = false;

  bool _bundled(String chain) {
    if (!chain.contains('~~/shaders/')) return false;
    for (final mode in [
      VideoUpscaleModeGlitch.fsr,
      ...VideoUpscaleModeGlitch.presets,
    ]) {
      final names = mode.shaders(mobile: false);
      if (sameShaderListGlitch(
        chain,
        names.map((name) => '~~/shaders/$name').join(';'),
      )) {
        return true;
      }
    }
    return false;
  }

  String target = '';
  bool get active => _saved != null;

  Future<void> set(NativePlayer native, String? shaders) async {
    if (shaders == null && !active && _checked) return;
    const key = 'glsl-shaders';
    final before = await native.getProperty(key);
    _checked = true;
    _saved ??= _bundled(before) ? '' : before;
    target = shaders ?? '';
    final desired = shaders ?? _saved!;
    if (!sameShaderListGlitch(before, desired)) {
      await native.setProperty(key, desired);
      if (!sameShaderListGlitch(await native.getProperty(key), desired)) {
        throw StateError('mpv did not apply glsl-shaders');
      }
    }
    if (shaders == null) _saved = null;
  }
}

class VideoEnhanceRuntimeGlitch {
  VideoEnhanceRuntimeGlitch(
    this.ref,
    this.player, {
    this.controller,
    int? sourceId,
    required String Function() hwdec,
    bool copyDecoder = false,
    this.cpuDeband = false,
    VideoPlatformGlitch? platform,
  }) : _platform = platform ?? VideoPlatformGlitch.current,
       _decoder = DecoderOverrideGlitch(
         hwdec,
         active: copyDecoder,
         override: (platform ?? VideoPlatformGlitch.current) == .linux
             ? memoryHwdecGlitch
             : planarHwdecGlitch,
       ) {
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
        _failures = 0;
        _shaderFailed = false;
        apply();
      }
    }, fireImmediately: true);
    _paramsSub = player.stream.videoParams.listen((_) {
      if (_onAndroid) {
        _androidChanged();
      } else {
        _syncSize();
      }
    });
    if (_onAndroid) controller?.rect.addListener(_androidChanged);
    _logSub = player.stream.log.listen((log) {
      if (_shaderFailed || !_shaderErrors.matches(log, _shaders.target)) return;
      _shaderFailed = true;
      if (_failures == 0) _warnFailed();
    });
  }

  static const channel = MethodChannel('com.alexmercerind/media_kit_video');

  final WidgetRef ref;
  final Player player;

  final VideoController? controller;
  final bool cpuDeband;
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
  final _shaders = ShaderOverrideGlitch();
  final DecoderOverrideGlitch _decoder;
  final _shaderErrors = ShaderErrorGlitch();
  bool _shaderFailed = false;
  int _failures = 0;
  bool _observing = false;
  double _fps = 0;

  NativePlayer get _native => player.platform as NativePlayer;
  final VideoPlatformGlitch _platform;
  bool get _apple => _platform == VideoPlatformGlitch.apple;
  bool get _onAndroid => _platform == VideoPlatformGlitch.android;

  bool get _mobile => _onAndroid || Platform.isIOS;
  bool _applyQueued = false;
  StreamSubscription<VideoParams>? _paramsSub;
  StreamSubscription<PlayerLog>? _logSub;
  bool _closed = false;
  VideoUpscaleModeGlitch? _warned;

  Future<void> _syncSize() async {
    final size = shaderOutputSizeGlitch(
      player.state.videoParams,
      on: _shaders.target.isNotEmpty,
    );
    try {
      await controller?.setSize(width: size?.$1, height: size?.$2);
    } catch (_) {}
  }

  AndroidVideoController? _android;
  (int, int)? _androidSize;

  void _androidChanged() {
    final size = _sourceSize(player.state.videoParams);
    if (size != _androidSize) {
      _androidSize = size;
      _failures = 0;
    }
    if (_failures > 1) return;
    if (_mode != VideoUpscaleModeGlitch.off ||
        _shaders.active ||
        _decoder.active ||
        _android?.videoParamsSubscription?.isPaused == true ||
        _failures > 0) {
      apply();
    }
  }

  Future<void> _warnInactiveUpscale(VideoUpscaleModeGlitch mode) async {
    await controller?.waitUntilFirstFrameRendered;
    for (var i = 0; i < 10 && !_closed && _mode == mode; i++) {
      final status = await _status();
      if (status['width'] != null) {
        if (status['upscale'] != mode.native) {
          _notForVideo(mode.title(_ko));
        }
        return;
      }
      await Future<void>.delayed(const Duration(seconds: 1));
    }
  }

  void apply() {
    if (_closed) return;
    if (!_applyQueued) {
      _applyQueued = true;
      _chain = _chain.catchError((_) {}).then((_) {
        _applyQueued = false;
        if (!_closed) return _apply();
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
          _shaders.target.isNotEmpty &&
          sameShaderListGlitch(shadersNow, _shaders.target) &&
          target != null &&
          target.width * target.height >= width * height * 1.69;
      final surface = shaderUp || _onAndroid ? target : null;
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
        outputWidth: vtUp ? outputWidth : surface?.width.toInt() ?? 0,
        outputHeight: vtUp ? outputHeight : surface?.height.toInt() ?? 0,
        upscale: _failures > 0 || _shaderFailed
            ? (ko ? '적용 실패' : 'Failed')
            : vtUp
            ? '${_mode.title(ko)} ${scale.toStringAsFixed(scale == scale.roundToDouble() ? 0 : 1)}x'
            : shaderUp
            ? _chainLabel(_mode)
            : _mode == VideoUpscaleModeGlitch.off
            ? shadersNow.trim().isEmpty
                  ? ''
                  : ko
                  ? '외부 셰이더'
                  : 'External shaders'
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

  void _warnFailed() => botToast(
    _ko ? '영상 향상 설정을 적용하지 못했습니다.' : 'Could not apply video enhancement.',
    second: 4,
  );

  void _notForVideo(String title) => botToast(
    _ko
        ? '이 영상에는 $title를 적용할 수 없습니다.'
        : '$title cannot be applied to this video.',
    second: 5,
  );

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
      _failures = 0;
    } catch (error) {
      if (!_closed && _mode == mode && _failures++ == 0) _warnFailed();
    }
  }

  Future<void> _applyShaders(VideoUpscaleModeGlitch mode) async {
    final on = mode != VideoUpscaleModeGlitch.off;
    final platform = await controller?.platform.future;
    final output = platform?.configuration;
    if (_closed || _mode != mode) return;
    final fallback = platform?.softwareFallbackGlitch ?? false;
    final hardware = !fallback && (output?.enableHardwareAcceleration ?? false);
    final params = player.state.videoParams;
    final android = _onAndroid;
    if (android && on && _sourceSize(params) == null) return;
    final fits = !android || shaderOutputSizeGlitch(params, on: true) != null;
    final decoded =
        !mode.planar ||
        !android ||
        !fits ||
        planarVideoGlitch(params.pixelformat);
    final next = output?.vo == 'gpu-next';
    final shaders = on && mode.native.isEmpty && hardware && decoded && fits
        ? await _shaderChain(mode, next)
        : '';
    bool current() =>
        !_closed &&
        _mode == mode &&
        (!android ||
            _sourceSize(params) == _sourceSize(player.state.videoParams));
    if (!current()) return;
    if (on && !_observing) {
      await _native.observeProperty('glsl-shaders', (value) async {
        if (_mode != VideoUpscaleModeGlitch.off &&
            _shaders.active &&
            !sameShaderListGlitch(value, _shaders.target)) {
          apply();
        }
      });
      _observing = true;
    }
    if (on &&
        _warned != mode &&
        (mode.native.isNotEmpty ? _nativeUpscale.isEmpty : shaders.isEmpty)) {
      _warned = mode;
      if (!fits) {
        botToast(
          _ko
              ? '이 해상도에서는 업스케일을 사용할 수 없습니다.'
              : 'Upscaling is unavailable at this resolution.',
          second: 5,
        );
      } else if (mode.native.isNotEmpty || fallback) {
        _unavailable(mode.title(_ko));
      } else if (!hardware) {
        botToast(
          android || _platform == VideoPlatformGlitch.windows
              ? _ko
                    ? '${mode.title(_ko)}는 하드웨어 가속을 켜야 적용됩니다.'
                    : '${mode.title(_ko)} needs hardware acceleration.'
              : _ko
              ? '${mode.title(_ko)}는 영상을 다시 열면 적용됩니다.'
              : '${mode.title(_ko)} applies after the video is reopened.',
          second: 5,
        );
      } else if (!decoded) {
        _notForVideo(mode.title(_ko));
      } else {
        botToast(
          _ko
              ? '${mode.title(_ko)} 셰이더 파일을 준비하지 못했습니다.'
              : 'Could not prepare the ${mode.title(_ko)} shader files.',
          second: 5,
        );
      }
    } else if (!on || shaders.isNotEmpty) {
      _warned = null;
    }
    final owned =
        _shaders.active || _android?.videoParamsSubscription?.isPaused == true;
    var applied = false;
    try {
      if (shaders.isNotEmpty && android && mode.planar) {
        await _decoder.set(_native, copy: true);
      }
      await _shaders.set(_native, on ? shaders : null);
      applied = shaders.isNotEmpty;
    } finally {
      if (platform is AndroidVideoController && current()) {
        _android = platform;
        try {
          if (owned || applied || _failures > 0) {
            await syncAndroidSurfaceGlitch(
              platform,
              params,
              on: applied,
              current: current,
            );
          }
        } finally {
          if ((!mode.planar || shaders.isEmpty) && current()) {
            await _decoder.set(_native, copy: false);
          }
        }
      } else if (!android) {
        await _syncSize();
      }
    }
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
      if (await target.exists()) continue;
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
    if ((await Future.wait(files.map((f) => f.exists()))).contains(false)) {
      return '';
    }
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
    if (!_mpvInterpolation) await _directDecoder();
    if (!wanted || _doublerAdded) return;
    await (controller?.waitUntilFirstFrameRendered ?? Future.value());
    if (_closed || mode != _interpolation || !_mpvInterpolation) return;
    try {
      await _memoryDecoder();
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
      await _directDecoder();
    }
  }

  Future<void> _memoryDecoder() async {
    if (_platform != VideoPlatformGlitch.linux) return;
    final output = await controller?.platform.future;
    if (_closed ||
        !(output?.configuration.enableHardwareAcceleration ?? false) ||
        _decoder.chosen().endsWith('-copy')) {
      return;
    }
    await _decoder.set(_native, copy: true);
  }

  Future<void> _directDecoder() async {
    if (_platform != VideoPlatformGlitch.linux ||
        cpuDeband ||
        !_decoder.active) {
      return;
    }
    await (controller?.waitUntilFirstFrameRendered ?? Future.value());
    if (_closed) return;
    try {
      await _decoder.set(_native, copy: false);
    } catch (_) {}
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
    controller?.rect.removeListener(_androidChanged);
    if (_android?.videoParamsSubscription?.isPaused == true) {
      unawaited(_android?.videoParamsSubscription?.cancel());
    }
    _paramsSub?.cancel();
    _logSub?.cancel();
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
