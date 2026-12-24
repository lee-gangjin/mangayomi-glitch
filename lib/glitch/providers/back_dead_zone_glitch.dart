import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/glitch/services/file_setting_glitch.dart';

class BackDeadZoneGlitch {
  BackDeadZoneGlitch._();

  static const values = [0, 20, 30, 40, 50, 60];
  static const fallback = 20;

  static bool valid(Object? value) => values.contains(value);

  static final store = FileSettingGlitch<int>(
    'glitch_back_dead_zone',
    fallback,
    (text) {
      final value = int.parse(text);
      return valid(value) ? value : fallback;
    },
  );

  static int get current => store.current;
  static set current(int value) => store.current = value;
  static Future<void> load() => store.load();
}

final backDeadZoneProviderGlitch =
    AsyncNotifierProvider<BackDeadZoneNotifierGlitch, int>(
      BackDeadZoneNotifierGlitch.new,
    );

class BackDeadZoneNotifierGlitch extends AsyncNotifier<int>
    with SerialWritesGlitch<int> {
  @override
  Future<int> build() async {
    await BackDeadZoneGlitch.load();
    return BackDeadZoneGlitch.current;
  }

  Future<void> set(int value) {
    if (!BackDeadZoneGlitch.valid(value)) throw RangeError.value(value);
    return writeGlitch(() => BackDeadZoneGlitch.store.save(value));
  }
}
