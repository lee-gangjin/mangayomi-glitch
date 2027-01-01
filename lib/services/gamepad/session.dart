import 'package:mangayomi/services/gamepad/evdev.dart';
import 'package:mangayomi/services/gamepad/keyboard.dart';

class PadSession {
  PadSession(this.keyboard);
  final PadKeyboard keyboard;
  var generation = 0;
  var active = false;

  (int, bool) configure({required bool enabled, required bool focused}) {
    generation++;
    active = enabled && focused;
    keyboard.release();
    return (generation, active);
  }

  void receive((int, List<int>, bool) message) {
    if (!active || message.$1 != generation) return;
    if (message.$3) {
      keyboard.release();
    } else {
      keyboard.update(
        message.$2.map((index) => PadControl.values[index]).toSet(),
      );
    }
  }

  void dispose() {
    active = false;
    generation++;
    keyboard.dispose();
  }
}
