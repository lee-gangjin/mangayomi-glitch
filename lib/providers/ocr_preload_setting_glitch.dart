import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/services/file_setting_glitch.dart';
import 'package:mangayomi/services/translate/device_ocr_glitch.dart';
import 'package:mangayomi/services/translate/page_translate_glitch.dart';

class OcrPreloadSettingGlitch {
  OcrPreloadSettingGlitch._();

  static final store = FileSettingGlitch<bool>(
    'glitch_ocr_preload',
    false,
    decodeBoolFileGlitch,
  );

  static bool get current => store.current;
  static Future<bool> read() => store.read();
  static Future<void> load() => store.load();
  static Future<void> save(bool value) => store.save(value);
}

Future<void> deviceOcrPreloadGlitch() async {
  await OcrPreloadSettingGlitch.load();
  if (!OcrPreloadSettingGlitch.current) return;
  final setting = await PageTranslateSettingGlitch.read();
  if (setting.ocr != PageTranslateSettingGlitch.ocrDevice) return;
  await deviceOcrWarmUpGlitch();
}

final ocrPreloadSettingProviderGlitch =
    AsyncNotifierProvider<OcrPreloadSettingNotifierGlitch, bool>(
      OcrPreloadSettingNotifierGlitch.new,
    );

class OcrPreloadSettingNotifierGlitch extends AsyncNotifier<bool>
    with SerialWritesGlitch<bool> {
  @override
  Future<bool> build() async {
    await OcrPreloadSettingGlitch.load();
    return OcrPreloadSettingGlitch.current;
  }

  Future<void> set(bool value) =>
      writeGlitch(() => OcrPreloadSettingGlitch.store.save(value));
}
