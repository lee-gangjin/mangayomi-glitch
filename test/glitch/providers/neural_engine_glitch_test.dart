import 'dart:io';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/providers/neural_engine_glitch.dart';
import 'package:mangayomi/services/upscale/npu_prepare_glitch.dart';
import 'package:mangayomi/services/upscale/upscale_metalfx_glitch.dart';

void main() {
  late Directory root;
  late ProviderContainer container;
  final bundle = ZipEncoder().encode(
    Archive()..addFile(ArchiveFile.string('libQnnHtp.so', 'library')),
  );
  final previousFetch = NpuPrepareGlitch.fetch;
  final previousRoot = NpuPrepareGlitch.root;
  final previousAndroid = NeuralEngineGlitch.android;
  final previousPlatform = NeuralEngineGlitch.platform;
  final previousSupported = NeuralEngineGlitch.npuSupported;

  setUp(() {
    root = Directory.systemTemp.createTempSync('neural_engine_glitch');
    NpuPrepareGlitch.root = () async => Directory('${root.path}/npu');
    NpuPrepareGlitch.size = bundle.length;
    NpuPrepareGlitch.hash = '${sha256.convert(bundle)}';
    NpuPrepareGlitch.fetch = (uri) async => Stream.value(bundle);
    NeuralEngineGlitch.file = () async => File('${root.path}/setting');
    NeuralEngineGlitch.android = true;
    NeuralEngineGlitch.platform = true;
    NeuralEngineGlitch.npuSupported = () async => true;
    NeuralEngineGlitch.npuDir = null;
    NeuralEngineGlitch.current = false;
    container = ProviderContainer();
  });
  tearDown(() {
    container.dispose();
    NpuPrepareGlitch.fetch = previousFetch;
    NpuPrepareGlitch.root = previousRoot;
    NpuPrepareGlitch.size = npuBundleSizeGlitch;
    NpuPrepareGlitch.hash = npuBundleHashGlitch;
    NeuralEngineGlitch.android = previousAndroid;
    NeuralEngineGlitch.platform = previousPlatform;
    NeuralEngineGlitch.npuSupported = previousSupported;
    NeuralEngineGlitch.npuDir = NeuralEngineGlitch.npuStopped = null;
    NeuralEngineGlitch.current = false;
    root.deleteSync(recursive: true);
  });

  test('a device without a Qualcomm NPU prepares the WebGPU runtime', () async {
    final previousOcr = NeuralEngineGlitch.ocrSupported;
    NeuralEngineGlitch.npuSupported = () async => false;
    NeuralEngineGlitch.ocrSupported = () async => true;
    try {
      await NeuralEngineGlitch.resolve();
      expect(NeuralEngineGlitch.platform, isFalse);
      expect(NeuralEngineGlitch.bundle, isTrue);
      expect(NpuPrepareGlitch.versions, gpuVersionsGlitch);
      expect(NpuPrepareGlitch.id, startsWith('1.29.0-webgpu-'));
      NeuralEngineGlitch.ocrSupported = () async => false;
      await NeuralEngineGlitch.resolve();
      expect(NeuralEngineGlitch.bundle, isFalse);
    } finally {
      NeuralEngineGlitch.ocrSupported = previousOcr;
      NeuralEngineGlitch.bundle = false;
      NpuPrepareGlitch.versions = npuVersionsGlitch;
    }
  });

  test('preparing moves from missing through downloading to ready', () async {
    final phases = <NpuPhaseGlitch>[];
    container.listen(
      npuPrepareProviderGlitch,
      (_, next) => phases.add(next.$1),
      fireImmediately: true,
    );
    final notifier = container.read(npuPrepareProviderGlitch.notifier);
    await notifier.prepare();
    expect(phases.toSet().toList(), [
      NpuPhaseGlitch.missing,
      NpuPhaseGlitch.downloading,
      NpuPhaseGlitch.ready,
    ]);
    expect(NeuralEngineGlitch.ready, isTrue);
    await notifier.delete();
    expect(container.read(npuPrepareProviderGlitch).$1, NpuPhaseGlitch.missing);
    expect(NeuralEngineGlitch.ready, isFalse);
    expect(Directory('${root.path}/npu').existsSync(), isFalse);
  });

  test('a failed download ends in failed and a retry can succeed', () async {
    NpuPrepareGlitch.hash = '${sha256.convert([0])}';
    final notifier = container.read(npuPrepareProviderGlitch.notifier);
    await notifier.prepare();
    expect(container.read(npuPrepareProviderGlitch).$1, NpuPhaseGlitch.failed);
    expect(notifier.error, isFormatException);
    expect(NeuralEngineGlitch.ready, isFalse);
    NpuPrepareGlitch.hash = '${sha256.convert(bundle)}';
    await notifier.prepare();
    expect(container.read(npuPrepareProviderGlitch).$1, NpuPhaseGlitch.ready);
  });

  test(
    'an unprepared device keeps a synced NPU choice and runs on the GPU',
    () async {
      await container.read(neuralEngineProviderGlitch.future);
      await container.read(neuralEngineProviderGlitch.notifier).set(true);
      expect(neuralEngineAppliesGlitch(1), isFalse);
      expect(coreMLAppliesGlitch(1), isFalse);
      expect(container.read(neuralEngineProviderGlitch).value, isTrue);
      expect(NeuralEngineGlitch.current, isTrue);
      await container.read(npuPrepareProviderGlitch.notifier).prepare();
      expect(neuralEngineAppliesGlitch(1), isTrue);
    },
  );

  test(
    'startup resolves the prepared directory only for this version',
    () async {
      NeuralEngineGlitch.npuSupported = () async => true;
      await container.read(npuPrepareProviderGlitch.notifier).prepare();
      NeuralEngineGlitch.npuDir = null;
      await NeuralEngineGlitch.resolve();
      expect(NeuralEngineGlitch.npuDir, endsWith(NpuPrepareGlitch.id));
      File('${NeuralEngineGlitch.npuDir}/attempt')
          .writeAsStringSync('waifu2x run');
      await NeuralEngineGlitch.resolve();
      expect(NeuralEngineGlitch.npuStopped, 'waifu2x run');
      NeuralEngineGlitch.current = true;
      expect(neuralEngineAppliesGlitch(1), isFalse);
      expect(
        ProviderContainer().read(npuPrepareProviderGlitch).$1,
        NpuPhaseGlitch.stopped,
      );
      NpuPrepareGlitch.versions = '9.9.9-9.9.9';
      await NeuralEngineGlitch.resolve();
      NpuPrepareGlitch.versions = npuVersionsGlitch;
      expect(NeuralEngineGlitch.npuDir, isNull);
      expect(NeuralEngineGlitch.npuStopped, isNull);
    },
  );
}
