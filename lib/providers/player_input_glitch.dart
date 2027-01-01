import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/services/file_setting_glitch.dart';

const playerSeekMaxSecondsGlitch = 3600;

bool validPlayerSeekSecondsGlitch(Object? value) =>
    value is int && value >= 1 && value <= playerSeekMaxSecondsGlitch;

class PlayerInputGlitch {
  const PlayerInputGlitch({this.clickControls = false, this.seekSeconds = 5});

  final bool clickControls;
  final int seekSeconds;

  void revealOnHover(void Function() reveal) {
    if (!clickControls) reveal();
  }

  bool revealOnClick(void Function() reveal) {
    if (!clickControls) return false;
    reveal();
    return true;
  }

  static final store = FileSettingGlitch<PlayerInputGlitch>(
    'glitch_player_input.json',
    const PlayerInputGlitch(),
    (text) {
      final json = jsonDecode(text);
      if (json is! Map) return const PlayerInputGlitch();
      return PlayerInputGlitch(
        clickControls: json['clickControls'] == true,
        seekSeconds: validPlayerSeekSecondsGlitch(json['seekSeconds'])
            ? json['seekSeconds'] as int
            : 5,
      );
    },
    (value) => {
      'clickControls': value.clickControls,
      'seekSeconds': value.seekSeconds,
    },
  );

  static PlayerInputGlitch get current => store.current;
  static set current(PlayerInputGlitch value) => store.current = value;
  static Future<File> Function() get file => store.file;
  static set file(Future<File> Function() value) => store.file = value;
  static Future<PlayerInputGlitch> read() => store.read();
  static Future<void> load() => store.load();

  static Future<PlayerInputGlitch> save(PlayerInputGlitch value) async {
    if (!validPlayerSeekSecondsGlitch(value.seekSeconds)) {
      throw ArgumentError.value(value.seekSeconds, 'seekSeconds');
    }
    return store.save(value);
  }
}

final playerInputProviderGlitch =
    AsyncNotifierProvider<PlayerInputNotifierGlitch, PlayerInputGlitch>(
      PlayerInputNotifierGlitch.new,
    );

class PlayerInputNotifierGlitch extends AsyncNotifier<PlayerInputGlitch>
    with SerialWritesGlitch<PlayerInputGlitch> {
  @override
  Future<PlayerInputGlitch> build() async {
    await PlayerInputGlitch.load();
    return PlayerInputGlitch.current;
  }

  Future<void> set({bool? clickControls, int? seekSeconds}) => writeGlitch(() {
    final current = PlayerInputGlitch.current;
    return PlayerInputGlitch.save(
      PlayerInputGlitch(
        clickControls: clickControls ?? current.clickControls,
        seekSeconds: seekSeconds ?? current.seekSeconds,
      ),
    );
  });
}
