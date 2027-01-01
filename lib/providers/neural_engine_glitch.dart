import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/services/file_setting_glitch.dart';
import 'package:mangayomi/services/upscale/npu_prepare_glitch.dart';
import 'package:mangayomi/utils/platform_utils.dart';

class NeuralEngineGlitch {
  NeuralEngineGlitch._();

  static final store = FileSettingGlitch<bool>(
    'glitch_neural_engine',
    false,
    decodeBoolFileGlitch,
  );

  static bool get current => store.current;
  static set current(bool value) => store.current = value;
  static set file(Future<File> Function() value) => store.file = value;
  static bool android = Platform.isAndroid;
  static bool platform = isApple;
  static bool bundle = false;
  static String? npuDir;
  static String? npuStopped;
  static bool get ready => !android || (npuDir != null && npuStopped == null);
  static Future<bool> Function() npuSupported = () async {
    try {
      return await const MethodChannel('glitch/image_npu')
              .invokeMethod<bool>('supported') ==
          true;
    } catch (_) {
      return false;
    }
  };
  static Future<bool> Function() ocrSupported = () async {
    try {
      return await const MethodChannel('glitch/page_ocr')
              .invokeMethod<bool>('supported') ==
          true;
    } catch (_) {
      return false;
    }
  };
  static Future<void>? _loading;

  static Future<bool> read() => store.read();

  static Future<void> load() =>
      _loading ??= Future.wait([store.load(), resolve()]).then((_) {});

  static Future<void> resolve() async {
    if (!android) return;
    platform = await npuSupported();
    bundle = platform || await ocrSupported();
    if (!bundle) return;
    if (!platform) {
      NpuPrepareGlitch.versions = gpuVersionsGlitch;
      NpuPrepareGlitch.size = gpuBundleSizeGlitch;
      NpuPrepareGlitch.hash = gpuBundleHashGlitch;
    }
    npuDir = await NpuPrepareGlitch.ready();
    try {
      npuStopped = await File('$npuDir/attempt').readAsString();
    } on FileSystemException {
      npuStopped = null;
    }
  }

  static Future<void> save(bool value) => store.save(value);
}

final neuralEngineProviderGlitch =
    AsyncNotifierProvider<NeuralEngineNotifierGlitch, bool>(
      NeuralEngineNotifierGlitch.new,
    );

class NeuralEngineNotifierGlitch extends AsyncNotifier<bool>
    with SerialWritesGlitch<bool> {
  @override
  Future<bool> build() async {
    await NeuralEngineGlitch.load();
    return NeuralEngineGlitch.current;
  }

  Future<void> set(bool value) =>
      writeGlitch(() => NeuralEngineGlitch.store.save(value));
}

enum NpuPhaseGlitch { missing, downloading, ready, failed, stopped }

final npuPrepareProviderGlitch =
    NotifierProvider<NpuPrepareNotifierGlitch, (NpuPhaseGlitch, int)>(
      NpuPrepareNotifierGlitch.new,
    );

class NpuPrepareNotifierGlitch extends Notifier<(NpuPhaseGlitch, int)> {
  @override
  (NpuPhaseGlitch, int) build() => (
    NeuralEngineGlitch.npuDir == null
        ? NpuPhaseGlitch.missing
        : NeuralEngineGlitch.npuStopped != null
        ? NpuPhaseGlitch.stopped
        : NpuPhaseGlitch.ready,
    0,
  );

  Object? error;

  Future<void> prepare() async {
    if (state.$1 == NpuPhaseGlitch.downloading) return;
    state = (NpuPhaseGlitch.downloading, 0);
    try {
      NeuralEngineGlitch.npuDir = await NpuPrepareGlitch.install((percent) {
        if (percent != state.$2) state = (NpuPhaseGlitch.downloading, percent);
      });
      state = (NpuPhaseGlitch.ready, 0);
    } catch (error) {
      this.error = error;
      state = (NpuPhaseGlitch.failed, 0);
    }
  }

  Future<void> delete() async {
    NeuralEngineGlitch.npuDir = NeuralEngineGlitch.npuStopped = null;
    state = (NpuPhaseGlitch.missing, 0);
    await NpuPrepareGlitch.delete();
  }
}
