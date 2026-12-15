import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/glitch/services/file_setting_glitch.dart';

class PageCurlSettingGlitch {
  PageCurlSettingGlitch._();

  static final store = FileSettingGlitch<bool>(
    'glitch_page_curl',
    false,
    decodeBoolFileGlitch,
  );
}

final pageCurlProviderGlitch =
    AsyncNotifierProvider<PageCurlNotifierGlitch, bool>(
      PageCurlNotifierGlitch.new,
    );

class PageCurlNotifierGlitch extends AsyncNotifier<bool>
    with SerialWritesGlitch<bool> {
  @override
  Future<bool> build() async {
    await PageCurlSettingGlitch.store.load();
    return PageCurlSettingGlitch.store.current;
  }

  Future<void> set(bool value) =>
      writeGlitch(() => PageCurlSettingGlitch.store.save(value));
}
