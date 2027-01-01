import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/services/file_setting_glitch.dart';

class SeekHideGlitch {
  SeekHideGlitch._();

  static final store = FileSettingGlitch<bool>(
    'glitch_seek_hide',
    false,
    decodeBoolFileGlitch,
  );

  static bool get current => store.current;
  static set current(bool value) => store.current = value;
  static Future<bool> read() => store.read();
  static Future<void> load() => store.load();
  static Future<void> save(bool value) => store.save(value);
}

final seekHideProviderGlitch =
    AsyncNotifierProvider<SeekHideNotifierGlitch, bool>(
      SeekHideNotifierGlitch.new,
    );

class SeekHideNotifierGlitch extends AsyncNotifier<bool>
    with SerialWritesGlitch<bool> {
  @override
  Future<bool> build() async {
    await SeekHideGlitch.load();
    return SeekHideGlitch.current;
  }

  Future<void> set(bool value) =>
      writeGlitch(() => SeekHideGlitch.store.save(value));
}
