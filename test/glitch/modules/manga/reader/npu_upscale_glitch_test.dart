import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/providers/neural_engine_glitch.dart';
import 'package:mangayomi/services/upscale/npu_prepare_glitch.dart';
import 'package:mangayomi/services/upscale/upscale_metalfx_glitch.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const npu = MethodChannel('glitch/image_npu');
  const metalfx = MethodChannel('glitch/image_metalfx');
  late bool previousAndroid, previousPlatform, previousCurrent;
  late Future<bool> Function() previousSupported;
  setUp(() {
    previousAndroid = NeuralEngineGlitch.android;
    previousPlatform = NeuralEngineGlitch.platform;
    previousCurrent = NeuralEngineGlitch.current;
    previousSupported = NeuralEngineGlitch.npuSupported;
    NpuPrepareGlitch.root = () async => Directory.systemTemp.createTemp('npu');
    NeuralEngineGlitch.npuDir = '/npu';
  });
  tearDown(() {
    NeuralEngineGlitch.android = previousAndroid;
    NeuralEngineGlitch.platform = previousPlatform;
    NeuralEngineGlitch.current = previousCurrent;
    NeuralEngineGlitch.npuSupported = previousSupported;
    NeuralEngineGlitch.npuDir = null;
    messenger.setMockMethodCallHandler(npu, null);
    messenger.setMockMethodCallHandler(metalfx, null);
  });

  test('Android resolves the platform from the NPU probe', () async {
    NeuralEngineGlitch.android = true;
    NeuralEngineGlitch.platform = false;
    NeuralEngineGlitch.npuSupported = () async => true;
    await NeuralEngineGlitch.resolve();
    expect(NeuralEngineGlitch.platform, isTrue);
    NeuralEngineGlitch.current = true;
    expect(neuralEngineAppliesGlitch(1), isFalse);
    NeuralEngineGlitch.npuDir = '/npu';
    expect(neuralEngineAppliesGlitch(1), isTrue);
    NeuralEngineGlitch.npuSupported = () async => false;
    await NeuralEngineGlitch.resolve();
    expect(NeuralEngineGlitch.platform, isFalse);
    expect(neuralEngineAppliesGlitch(1), isFalse);
  });

  test('the probe treats a missing channel as unsupported', () async {
    NeuralEngineGlitch.android = true;
    expect(await NeuralEngineGlitch.npuSupported(), isFalse);
    messenger.setMockMethodCallHandler(npu, (call) async => true);
    expect(await NeuralEngineGlitch.npuSupported(), isTrue);
  });

  test('Android routes the neural process to the NPU channel', () async {
    NeuralEngineGlitch.android = true;
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(npu, (call) async {
      calls.add(call);
      return call.method == 'run' ? 1 : null;
    });
    messenger.setMockMethodCallHandler(metalfx, (call) async {
      fail('MetalFX channel must not be used on Android');
    });
    expect(
      await upscaleNeuralGlitch(
        '/in',
        '/out',
        3,
        2000000,
        Completer<void>().future,
      ),
      1,
    );
    final run = calls.singleWhere((c) => c.method == 'run');
    expect(run.arguments, {
      'id': isA<int>(),
      'source': '/in',
      'target': '/out',
      'limit': 2000000,
      'model': 'realcugan',
      'dir': '/npu',
    });
    pauseMetalFXGlitch(true);
    await Future<void>.delayed(Duration.zero);
    expect(calls.last.method, 'pause');
    expect(calls.last.arguments, {'paused': true});
  });

  test('cancellation reaches the NPU channel for an unfinished job', () async {
    NeuralEngineGlitch.android = true;
    final cancel = Completer<void>();
    final started = Completer<void>();
    final finish = Completer<int>();
    final methods = <String>[];
    messenger.setMockMethodCallHandler(npu, (call) async {
      methods.add(call.method);
      if (call.method == 'run') {
        started.complete();
        return finish.future;
      }
      return null;
    });
    final result = upscaleNpuGlitch('/in', '/out', 1, 1, cancel.future);
    await started.future;
    cancel.complete();
    await Future<void>.delayed(Duration.zero);
    expect(methods, ['run', 'cancel']);
    finish.complete(0);
    expect(await result, 0);
  });

  test('outside Android the neural process never touches the NPU', () async {
    NeuralEngineGlitch.android = false;
    final npuCalls = <String>[];
    messenger.setMockMethodCallHandler(npu, (call) async {
      npuCalls.add(call.method);
      return 1;
    });
    messenger.setMockMethodCallHandler(metalfx, (call) async => 1);
    final root = await Directory.systemTemp.createTemp('models-missing');
    const paths = MethodChannel('plugins.flutter.io/path_provider');
    messenger.setMockMethodCallHandler(paths, (call) async => root.path);
    addTearDown(() async {
      messenger.setMockMethodCallHandler(paths, null);
      await root.delete(recursive: true);
    });
    expect(
      await upscaleNeuralGlitch('/in', '/out', 1, 1, Completer<void>().future),
      -5,
    );
    expect(npuCalls, isEmpty);
  });
}
