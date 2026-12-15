import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/glitch/providers/neural_engine_glitch.dart';
import 'package:mangayomi/glitch/services/upscale/remote_upscale_glitch.dart';
import 'package:mangayomi/glitch/services/upscale/remote_upscale_server_limit_glitch.dart';
import 'package:mangayomi/glitch/services/upscale/upscale_engine_glitch.dart';
import 'package:mangayomi/glitch/services/upscale/upscale_metalfx_glitch.dart';

int _rust((String, String, int, int, String) request) {
  File('${request.$1}.rust').writeAsStringSync('${request.$4}');
  File('${request.$1}.generation').writeAsStringSync('${request.$3}');
  File(request.$1).copySync(request.$2);
  return 1;
}

Future<int> _neural(
  String source,
  String target,
  int mode,
  int limit,
  Future<void> cancelled,
) async {
  File('$source.neural').writeAsStringSync('$mode');
  if (File('$source.unsupported').existsSync()) return -3;
  File(source).copySync(target);
  return 1;
}

void main() {
  late Directory dir;
  late File source;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('neural-engine');
    source = File('${dir.path}/page')..writeAsBytesSync([1, 2, 3]);
    NeuralEngineGlitch.current = true;
    NeuralEngineGlitch.platform = true;
  });
  tearDown(() {
    NeuralEngineGlitch.current = false;
    NeuralEngineGlitch.platform = Platform.isIOS || Platform.isMacOS;
    dir.deleteSync(recursive: true);
  });

  UpscaleEngineGlitch engine() => UpscaleEngineGlitch(
    modelDirectory: (_) async => "test-models",
    serverLimit: RemoteUpscaleServerLimitGlitch(fetch: (_, _) async => 1),
    directory: () async => dir,
    process: _rust,
    coreMLProcess: _neural,
    remoteConfig: () async => const RemoteUpscaleConfigGlitch(),
    remoteActive: () => false,
    cancelNative: () => 41,
    pauseNative: (_) {},
  );

  test(
    'toggle routes Core ML modes to the neural path with its own cache key',
    () async {
      final output = await engine().run(UpscaleJobGlitch(), source.path, 1);
      expect(output, isNotNull);
      expect(output, contains('/1-ne1-'));
      expect(File('${source.path}.neural').readAsStringSync(), '1');
      expect(File('${source.path}.rust').existsSync(), isFalse);
    },
  );

  test(
    'modes without a Core ML model and the off toggle stay on Rust',
    () async {
      final anime4k = await engine().run(UpscaleJobGlitch(), source.path, 2);
      expect(anime4k, contains('/2-'));
      expect(File('${source.path}.neural').existsSync(), isFalse);
      NeuralEngineGlitch.current = false;
      final plain = await engine().run(UpscaleJobGlitch(), source.path, 1);
      expect(plain, contains('/1-'));
      expect(plain, isNot(contains('-ne1-')));
      expect(File('${source.path}.neural').readAsStringSync(), '1');
      expect(File('${source.path}.rust').readAsStringSync(), '2');
      expect(neuralEngineAppliesGlitch(1), isFalse);
      expect(coreMLAppliesGlitch(1), isTrue);
    },
  );

  test('an unsupported device falls back to Rust for the same job', () async {
    File('${source.path}.unsupported').writeAsStringSync('');
    final output = await engine().run(UpscaleJobGlitch(), source.path, 4);
    expect(output, isNotNull);
    expect(File('${source.path}.neural').readAsStringSync(), '4');
    expect(File('${source.path}.rust').readAsStringSync(), '4');
    expect(File('${source.path}.generation').readAsStringSync(), '41');
  });

  test(
    'JaNai SPAN uses Neural Engine, then GPU when unsupported or disabled',
    () async {
      expect(neuralModelGlitch(8), 'janai-span');
      final output = await engine().run(UpscaleJobGlitch(), source.path, 8);
      expect(output, contains('/8-ne1-'));
      expect(File('${source.path}.neural').readAsStringSync(), '8');
      File(output!).deleteSync();
      File('${source.path}.unsupported').writeAsStringSync('');
      expect(await engine().run(UpscaleJobGlitch(), source.path, 8), isNotNull);
      expect(File('${source.path}.rust').readAsStringSync(), '8');
      NeuralEngineGlitch.current = false;
      expect(
        await engine().run(UpscaleJobGlitch(), source.path, 8),
        contains('/8-'),
      );
    },
  );

  test('setting persists through its file', () async {
    NeuralEngineGlitch.file = () async =>
        File('${dir.path}/glitch_neural_engine');
    await NeuralEngineGlitch.save(true);
    expect(await NeuralEngineGlitch.read(), isTrue);
    await NeuralEngineGlitch.save(false);
    expect(await NeuralEngineGlitch.read(), isFalse);
  });

  test('prepared Android NPU does not require a GPU model download', () async {
    final previousAndroid = NeuralEngineGlitch.android;
    NeuralEngineGlitch.android = true;
    NeuralEngineGlitch.npuDir = '/prepared-npu';
    addTearDown(() {
      NeuralEngineGlitch.android = previousAndroid;
      NeuralEngineGlitch.npuDir = null;
    });
    final local = UpscaleEngineGlitch(
      directory: () async => dir,
      modelDirectory: (_) async =>
          throw StateError('GPU download must not be required'),
      coreMLProcess: _neural,
      remoteConfig: () async => const RemoteUpscaleConfigGlitch(),
      remoteActive: () => false,
      cancelNative: () => 41,
      pauseNative: (_) {},
    );
    expect(await local.run(UpscaleJobGlitch(), source.path, 1), isNotNull);
    File('${source.path}.unsupported').writeAsStringSync('');
    final fallback = UpscaleEngineGlitch(
      directory: () async => dir,
      modelDirectory: (_) async => null,
      coreMLProcess: _neural,
      remoteConfig: () async => const RemoteUpscaleConfigGlitch(),
      remoteActive: () => false,
      cancelNative: () => 41,
      pauseNative: (_) {},
    );
    final missing = UpscaleJobGlitch();
    expect(await fallback.run(missing, source.path, 3), isNull);
    expect(missing.failure, 'model_missing');
  });
}
