import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/modules/manga/detail/tv/episode_menu_glitch.dart';

void main() {
  KeyEvent down(LogicalKeyboardKey k) => KeyDownEvent(
    physicalKey: PhysicalKeyboardKey.enter,
    logicalKey: k,
    timeStamp: Duration.zero,
  );
  KeyEvent repeat(LogicalKeyboardKey k) => KeyRepeatEvent(
    physicalKey: PhysicalKeyboardKey.enter,
    logicalKey: k,
    timeStamp: Duration.zero,
  );
  KeyEvent up(LogicalKeyboardKey k) => KeyUpEvent(
    physicalKey: PhysicalKeyboardKey.enter,
    logicalKey: k,
    timeStamp: Duration.zero,
  );

  test('held OK opens the menu, a short OK plays, other keys pass', () {
    var taps = 0, holds = 0;
    final hold = TvHoldGlitch();
    KeyEventResult? send(KeyEvent e) =>
        hold.handle(e, tap: () => taps++, hold: () => holds++);
    expect(send(down(LogicalKeyboardKey.select)), KeyEventResult.handled);
    expect(taps, 0);
    expect(send(up(LogicalKeyboardKey.select)), KeyEventResult.handled);
    expect((taps, holds), (1, 0));
    send(down(LogicalKeyboardKey.select));
    send(repeat(LogicalKeyboardKey.select));
    send(repeat(LogicalKeyboardKey.select));
    expect((taps, holds), (1, 0));
    send(up(LogicalKeyboardKey.select));
    expect((taps, holds), (1, 1));
    expect(send(down(LogicalKeyboardKey.contextMenu)), KeyEventResult.handled);
    expect(holds, 2);
    expect(send(up(LogicalKeyboardKey.select)), KeyEventResult.handled);
    expect(send(repeat(LogicalKeyboardKey.select)), KeyEventResult.handled);
    expect(send(up(LogicalKeyboardKey.select)), KeyEventResult.handled);
    expect((taps, holds), (1, 2));
    expect(send(down(LogicalKeyboardKey.arrowDown)), isNull);
  });

  test('without a menu the row still plays on key down', () {
    var taps = 0;
    final hold = TvHoldGlitch();
    expect(
      hold.handle(down(LogicalKeyboardKey.enter), tap: () => taps++),
      KeyEventResult.handled,
    );
    expect(taps, 1);
    expect(
      hold.handle(up(LogicalKeyboardKey.enter), tap: () => taps++),
      isNull,
    );
    expect(
      hold.handle(down(LogicalKeyboardKey.contextMenu), tap: () => taps++),
      isNull,
    );
    expect(taps, 1);
  });
}
