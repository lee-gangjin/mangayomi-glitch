import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/providers/ocr_compute_units_glitch.dart';
import 'package:mangayomi/services/translate/device_ocr_glitch.dart';
import 'package:mangayomi/utils/log/logger.dart';

import '../services/translate/device_ocr_fake_glitch.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late DeviceOcrFakeGlitch fake;
  setUp(() async {
    fake = await DeviceOcrFakeGlitch.install();
    fake.backend = 'coreml units=cpuAndGPU';
    fake.reportLines = ['load units=gpu', 'plan det units=cpuAndGPU gpu=3'];
    File('${fake.root.path}/p0.png').writeAsBytesSync([]);
    addTearDown(fake.uninstall);
  });

  test('the load call carries the saved choice and reports once', () async {
    final lines = <String>[];
    deviceOcrLogGlitch = lines.add;
    addTearDown(() => deviceOcrLogGlitch = AppLogger.log);
    await deviceOcrWarmUpGlitch();
    expect(fake.units, ['auto']);
    expect(fake.calls, ['load', 'report']);
    expect(deviceOcrBackendGlitch.value, 'coreml units=cpuAndGPU');
    await Future<void>.delayed(Duration.zero);
    expect(lines, [
      '[GlitchOcr] load units=gpu',
      '[GlitchOcr] plan det units=cpuAndGPU gpu=3',
    ]);

    await OcrComputeUnitsGlitch.store.save('gpu');
    await OcrComputeUnitsGlitch.decodeStore.save('cpu');
    await deviceRecognizePageGlitch('${fake.root.path}/p0.png');
    expect(fake.units, ['auto', 'gpu']);
    expect(fake.decodes, ['auto', 'cpu']);
    expect(fake.calls.where((c) => c == 'report').length, 2);
  });

  test('no report is fetched while app logs are off', () async {
    await deviceOcrWarmUpGlitch();
    expect(fake.calls, ['load']);
  });

  test('an unknown or retired stored value reads as auto', () async {
    await OcrComputeUnitsGlitch.store.save('bogus');
    expect(await OcrComputeUnitsGlitch.store.read(), 'auto');
    await OcrComputeUnitsGlitch.store.save('npu');
    expect(await OcrComputeUnitsGlitch.store.read(), 'auto');
    expect(ocrComputeUnitChoicesGlitch, ['auto', 'gpu', 'cpu']);
  });
}
