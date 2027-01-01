import 'package:flutter/services.dart';
import 'package:mangayomi/providers/seek_hide_glitch.dart';
import 'package:mangayomi/providers/player_input_glitch.dart';
import 'package:mangayomi/modules/reader_common/key_bindings.dart';
import 'package:mangayomi/utils/platform_utils.dart';

Map<PlayerShortcut, VoidCallback> mobileSeekShortcutsGlitch(
  void Function(int seconds) seekBy,
) => isTv
    ? const {}
    : {
        PlayerShortcut.seekBackShort: () =>
            seekBy(-PlayerInputGlitch.current.seekSeconds),
        PlayerShortcut.seekForwardShort: () =>
            seekBy(PlayerInputGlitch.current.seekSeconds),
      };

const _seekShortcuts = [
  PlayerShortcut.seekBackShort,
  PlayerShortcut.seekForwardShort,
  PlayerShortcut.seekBackLong,
  PlayerShortcut.seekForwardLong,
];

bool seekRevealsControlsGlitch(KeyEvent event, KeyBindings bindings) =>
    !SeekHideGlitch.current ||
    !_seekShortcuts
        .expand((shortcut) => bindings[shortcut] ?? const <KeyCombo>[])
        .any(
          (combo) => combo.activator.accepts(event, HardwareKeyboard.instance),
        );
