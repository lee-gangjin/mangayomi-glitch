import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/services/file_setting_glitch.dart';

class DownloadTranslateSettingGlitch {
  DownloadTranslateSettingGlitch._();

  static final store = FileSettingGlitch<bool>(
    'glitch_download_translate',
    false,
    decodeBoolFileGlitch,
  );

  static bool get current => store.current;
  static Future<bool> read() => store.read();
  static Future<void> load() => store.load();
  static Future<void> save(bool value) => store.save(value);
}

final downloadTranslateSettingProviderGlitch =
    AsyncNotifierProvider<DownloadTranslateSettingNotifierGlitch, bool>(
      DownloadTranslateSettingNotifierGlitch.new,
    );

class DownloadTranslateSettingNotifierGlitch extends AsyncNotifier<bool>
    with SerialWritesGlitch<bool> {
  @override
  Future<bool> build() async {
    await DownloadTranslateSettingGlitch.load();
    return DownloadTranslateSettingGlitch.current;
  }

  Future<void> set(bool value) =>
      writeGlitch(() => DownloadTranslateSettingGlitch.store.save(value));
}
