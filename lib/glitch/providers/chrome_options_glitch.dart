import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/glitch/services/file_setting_glitch.dart';

enum ChromeOptionGlitch {
  menuAlways('glitch_menu_always'),
  duoReaderRail('glitch_duo_reader_rail'),
  adaptiveGround('glitch_adaptive_ground');

  const ChromeOptionGlitch(this.file);
  final String file;

  static final stores = {
    for (final option in values)
      option: FileSettingGlitch<bool>(option.file, false, decodeBoolFileGlitch),
  };

  FileSettingGlitch<bool> get store => stores[this]!;
  bool get current => store.current;

  String title(bool ko) => switch (this) {
    menuAlways => ko ? '하단 메뉴 항상 표시' : 'Always show bottom menu',
    duoReaderRail => ko ? '듀오 뷰어 우측 레일' : 'Duo reader right rail',
    adaptiveGround => ko ? '적응형 바탕색' : 'Adaptive background',
  };

  static final changes = ValueNotifier<int>(0);

  static Future<void> load() =>
      Future.wait([for (final store in stores.values) store.load()]);
}

final chromeOptionProviderGlitch =
    AsyncNotifierProvider.family<
      ChromeOptionNotifierGlitch,
      bool,
      ChromeOptionGlitch
    >(ChromeOptionNotifierGlitch.new);

class ChromeOptionNotifierGlitch extends AsyncNotifier<bool>
    with SerialWritesGlitch<bool> {
  ChromeOptionNotifierGlitch(this.option);
  final ChromeOptionGlitch option;

  @override
  Future<bool> build() async {
    await option.store.load();
    return option.current;
  }

  Future<void> set(bool value) => writeGlitch(() async {
    final saved = await option.store.save(value);
    ChromeOptionGlitch.changes.value++;
    return saved;
  });
}

bool chromeOptionGlitch(WidgetRef ref, ChromeOptionGlitch option) =>
    ref.watch(chromeOptionProviderGlitch(option)).asData?.value ??
    option.current;
