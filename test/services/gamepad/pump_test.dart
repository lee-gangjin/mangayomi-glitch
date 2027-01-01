import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/services/gamepad/evdev.dart';

import '../../../tool/gamepad_fixture.dart' as fixture;

void main() {
  test('production pump runs process-local device fixtures', () {
    fixture.main(
      const bool.fromEnvironment('GAMEPAD_DIAGNOSTICS')
          ? ['--diagnostics']
          : [],
    );
  });
  test('permission failures retry without opening virtual duplicates', () {
    const physical = PadDevice('physical', 'physical', virtual: false);
    const virtual = PadDevice('virtual', 'virtual', virtual: true);
    final opened = <PadDevice>[];
    final pump = PadPump(
      scan: () => [physical, virtual],
      open: (device) {
        opened.add(device);
        return null;
      },
      emit: (_, _) {},
    );
    pump.configure(true);
    for (var n = 0; n <= 250; n++) {
      pump.tick();
    }
    expect(opened, [physical, physical]);
    pump.configure(false);
    pump.tick();
    expect(opened, hasLength(2));
  });
}
