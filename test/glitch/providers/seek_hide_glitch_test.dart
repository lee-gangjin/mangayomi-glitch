import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/modules/anime/utils/mobile_seek_shortcuts_glitch.dart';
import 'package:mangayomi/providers/seek_hide_glitch.dart';
import 'package:mangayomi/modules/reader_common/key_bindings.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tearDown(() => SeekHideGlitch.current = false);

  test('seek keys stop revealing controls only while the option is on', () {
    KeyEvent key(LogicalKeyboardKey logical, PhysicalKeyboardKey physical) =>
        KeyDownEvent(
          physicalKey: physical,
          logicalKey: logical,
          timeStamp: Duration.zero,
        );
    final left = key(
      LogicalKeyboardKey.arrowLeft,
      PhysicalKeyboardKey.arrowLeft,
    );
    final up = key(LogicalKeyboardKey.arrowUp, PhysicalKeyboardKey.arrowUp);
    final bindings = <Enum, List<KeyCombo>>{
      PlayerShortcut.seekBackShort: const [
        KeyCombo(LogicalKeyboardKey.arrowLeft),
      ],
    };
    expect(seekRevealsControlsGlitch(left, bindings), isTrue);
    SeekHideGlitch.current = true;
    expect(seekRevealsControlsGlitch(left, bindings), isFalse);
    expect(seekRevealsControlsGlitch(up, bindings), isTrue);
    expect(seekRevealsControlsGlitch(left, const {}), isTrue);
  });
}
