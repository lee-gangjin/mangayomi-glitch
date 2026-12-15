import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/glitch/services/file_setting_glitch.dart';

class SkipChapterPageGlitch {
  SkipChapterPageGlitch._();

  static final store = FileSettingGlitch<bool>(
    'glitch_skip_chapter_page',
    false,
    decodeBoolFileGlitch,
  );

  static bool get current => store.current;
  static set current(bool value) => store.current = value;
  static Future<void> load() => store.load();
}

final skipChapterPageProviderGlitch =
    AsyncNotifierProvider<SkipChapterPageNotifierGlitch, bool>(
      SkipChapterPageNotifierGlitch.new,
    );

class SkipChapterPageNotifierGlitch extends AsyncNotifier<bool>
    with SerialWritesGlitch<bool> {
  @override
  Future<bool> build() async {
    await SkipChapterPageGlitch.load();
    return SkipChapterPageGlitch.current;
  }

  Future<void> set(bool value) =>
      writeGlitch(() => SkipChapterPageGlitch.store.save(value));
}
