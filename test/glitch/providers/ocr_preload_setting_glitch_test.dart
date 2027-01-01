import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/providers/ocr_preload_setting_glitch.dart';
import 'package:mangayomi/services/translate/device_ocr_glitch.dart';
import 'package:mangayomi/services/translate/page_translate_glitch.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import '../services/translate/device_ocr_fake_glitch.dart';

class _Paths extends PathProviderPlatform {
  _Paths(this.path);
  final String path;
  @override
  Future<String?> getApplicationSupportPath() async => path;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  for (final (option, ocr, installed, loads) in [
    (true, PageTranslateSettingGlitch.ocrDevice, true, true),
    (false, PageTranslateSettingGlitch.ocrDevice, true, false),
    (true, PageTranslateSettingGlitch.ocrPlatform, true, false),
    (true, PageTranslateSettingGlitch.ocrDevice, false, false),
  ]) {
    test(
      'startup preload option=$option ocr=$ocr installed=$installed',
      () async {
        final root = await Directory.systemTemp.createTemp('ocr-preload');
        final previous = PathProviderPlatform.instance;
        PathProviderPlatform.instance = _Paths(root.path);
        final fake = await DeviceOcrFakeGlitch.install();
        addTearDown(() async {
          PathProviderPlatform.instance = previous;
          await fake.uninstall();
          await root.delete(recursive: true);
        });
        await OcrPreloadSettingGlitch.save(option);
        await PageTranslateSettingGlitch(enabled: true, ocr: ocr).save();
        if (!installed) {
          await deviceOcrStoreGlitch.load();
          deviceOcrStoreGlitch.installedModes.remove(deviceOcrModelModeGlitch);
        }

        await deviceOcrPreloadGlitch();

        expect(fake.calls.contains('load'), loads);
      },
    );
  }
}
