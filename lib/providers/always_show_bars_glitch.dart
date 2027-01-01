import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/services/file_setting_glitch.dart';
import 'package:mangayomi/utils/duo_glitch.dart';

enum SystemBarsSurfaceGlitch { manga, player, novel }

typedef SystemBarsValuesGlitch = Map<SystemBarsSurfaceGlitch, bool>;

SystemBarsValuesGlitch _off() => {
  for (final s in SystemBarsSurfaceGlitch.values) s: false,
};

class AlwaysShowBarsGlitch {
  AlwaysShowBarsGlitch._();

  static final store = FileSettingGlitch<SystemBarsValuesGlitch>(
    'glitch_system_bars.json',
    _off(),
    (text) {
      final decoded = jsonDecode(text);
      if (decoded is! Map) return _off();
      return {
        for (final s in SystemBarsSurfaceGlitch.values)
          s: decoded[s.name] == true,
      };
    },
    (values) => {for (final e in values.entries) e.key.name: e.value},
  );

  static SystemBarsValuesGlitch get current => store.current;
  static set current(SystemBarsValuesGlitch value) => store.current = value;
  static set file(Future<File> Function() value) => store.file = value;

  static bool alwaysShow(SystemBarsSurfaceGlitch surface) =>
      current[surface] ?? false;

  static Future<SystemBarsValuesGlitch> read() => store.read();
  static Future<void> load() => store.load();
  static Future<void> save(SystemBarsValuesGlitch values) =>
      store.save(Map.of(values));
}

void hideSystemBarsGlitch(SystemBarsSurfaceGlitch surface) {
  if (AlwaysShowBarsGlitch.alwaysShow(surface)) return;
  if (surface != SystemBarsSurfaceGlitch.player && duoReaderRailViewGlitch()) {
    return;
  }
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersive);
}

final systemBarsProviderGlitch =
    AsyncNotifierProvider<SystemBarsNotifierGlitch, SystemBarsValuesGlitch>(
      SystemBarsNotifierGlitch.new,
    );

class SystemBarsNotifierGlitch extends AsyncNotifier<SystemBarsValuesGlitch>
    with SerialWritesGlitch<SystemBarsValuesGlitch> {
  @override
  Future<SystemBarsValuesGlitch> build() async {
    await AlwaysShowBarsGlitch.load();
    return AlwaysShowBarsGlitch.current;
  }

  Future<void> set(SystemBarsSurfaceGlitch surface, bool value) => writeGlitch(
    () => AlwaysShowBarsGlitch.store.save({
      ...AlwaysShowBarsGlitch.current,
      surface: value,
    }),
  );
}
