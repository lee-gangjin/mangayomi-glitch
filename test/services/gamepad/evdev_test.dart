import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/services/gamepad/evdev.dart';

void main() {
  test('Bluetooth UHID is physical while Steam remains virtual', () {
    const path =
        '/sys/devices/virtual/misc/uhid/0005:045E:0B22.0001/input/input1';
    final bluetooth = PadDevice(
      'bt',
      path,
      virtual: virtualGamepad(path, '0005', '045e', '0b22'),
    );
    final steam = PadDevice(
      'steam',
      path,
      virtual: virtualGamepad(path, '0005', '28de', '11ff'),
    );
    expect(bluetooth.virtual, isFalse);
    expect(steam.virtual, isTrue);
    expect(gamepadCandidates([steam, bluetooth]), [bluetooth]);
    expect(virtualGamepad(path, '0003', '045e', '0b22'), isTrue);
    expect(
      virtualGamepad(
        '/sys/devices/virtual/input/input2',
        '0005',
        '045e',
        '0b22',
      ),
      isTrue,
    );
    expect(
      virtualGamepad('/sys/devices/usb/input/input2', '0003', '045e', '0b12'),
      isFalse,
    );
  });
  test('xpad Xbox Series 045e:0b12 share capability remains a gamepad', () {
    final keys = {0x130, 0x131, 0x13b, 167};
    expect(isGamepad(keys.contains, {0, 1}.contains, false), isTrue);
    for (final extra in [1, 30, 166, 168, 0x110, 0x14a]) {
      expect(
        isGamepad({...keys, extra}.contains, {0, 1}.contains, false),
        isFalse,
      );
    }
    expect(isGamepad({167}.contains, {0, 1}.contains, false), isFalse);
    expect(isGamepad(keys.contains, <int>{}.contains, false), isFalse);
    expect(isGamepad(keys.contains, {0, 1}.contains, true), isFalse);
    final decoder = PadDecoder({})..frame();
    for (final value in [1, 2, 0]) {
      decoder.update(1, 167, value);
      expect(decoder.frame(), isEmpty);
      expect(decoder.buttons, isEmpty);
    }
  });
  const ranges = {0: PadAxis(-32768, 32767, 0), 1: PadAxis(-32768, 32767, 0)};
  test('rejects keyboards, mice, QEMU tablets and RustDesk aggregates', () {
    bool accepts(Set<int> keys, Set<int> axes, {bool relative = false}) =>
        isGamepad(keys.contains, axes.contains, relative);
    expect(accepts({0x130, 0x131}, {0, 1}), isTrue);
    expect(accepts({0x130, 0x131, 0x220, 0x221, 0x222, 0x223}, {}), isTrue);
    expect(accepts({0x110, 0x111}, {0, 1}), isFalse);
    expect(accepts({0x14a}, {0, 1}), isFalse);
    expect(accepts({0x130, 0x131, 0x14a}, {0, 1}), isFalse);
    expect(accepts({0x130, 0x131, 30}, {0, 1}), isFalse);
    expect(accepts({0x130, 0x131, 0x110}, {0, 1}), isFalse);
    expect(accepts({0x130, 0x131}, {0, 1}, relative: true), isFalse);
    expect(accepts({0x130, 0x131}, {}), isFalse);
  });

  test('sysfs word size and malformed bitmaps fail closed', () {
    expect(bitmapBit('3000000000000 0 0 0 0', 0x130), isTrue);
    expect(bitmapBit('30000 0 0 0 0 0 0 0 0 0', 0x130, wordBits: 32), isTrue);
    expect(bitmapBit('', 0x130), isFalse);
    expect(bitmapBit('oops', 1), isFalse);
  });

  test(
    'physical plus Steam virtual chooses only physical; virtual alone works',
    () {
      const physical = PadDevice(
        '/dev/input/event2',
        '/devices/usb/pad',
        virtual: false,
      );
      const steam = PadDevice(
        '/dev/input/event3',
        '/devices/virtual/28de:11ff',
        virtual: true,
      );
      expect(gamepadCandidates([steam, physical]), [physical]);
      expect(gamepadCandidates([steam]), [steam]);
      expect(gamepadCandidates([]), isEmpty);
    },
  );

  test('scanner uses capabilities before considering any event node', () {
    final dir = Directory.systemTemp.createTempSync('gamepad-sysfs-');
    addTearDown(() => dir.deleteSync(recursive: true));
    void device(int n, String keys, String path) {
      final base = Directory('${dir.path}/$path')..createSync(recursive: true);
      Directory('${base.path}/capabilities').createSync();
      Directory('${base.path}/id').createSync();
      File('${base.path}/capabilities/key').writeAsStringSync(keys);
      File('${base.path}/capabilities/abs').writeAsStringSync('3');
      File('${base.path}/capabilities/rel').writeAsStringSync('0');
      File('${base.path}/id/vendor').writeAsStringSync('28de');
      File('${base.path}/id/product').writeAsStringSync('11ff');
      File('${base.path}/id/bustype').writeAsStringSync('0003');
      Directory('${dir.path}/event$n').createSync();
      Link('${dir.path}/event$n/device').createSync(base.path);
    }

    device(0, '3000000000000 0 0 0 0', 'virtual/pad');
    device(1, '30000 0 0 0 0', 'mouse');
    final found = scanGamepads(sysInput: dir.path);
    expect(found.map((d) => d.path), ['/dev/input/event0']);
    expect(found.single.virtual, isTrue);
  });

  test('buttons act once; neutral required on attach and reconnect', () {
    for (final (code, control) in [
      (0x130, PadControl.confirm),
      (0x131, PadControl.back),
      (0x13b, PadControl.playPause),
    ]) {
      final decoder = PadDecoder(ranges)..update(1, code, 1);
      expect(decoder.frame(), isEmpty);
      decoder.update(1, code, 0);
      expect(decoder.frame(), isEmpty);
      decoder.update(1, code, 1);
      expect(decoder.frame(), {control});
      decoder.update(1, code, 2);
      expect(decoder.frame(), {control});
      decoder.update(1, code, 0);
      expect(decoder.frame(), isEmpty);
      final reconnected = PadDecoder(ranges)..update(1, code, 1);
      expect(reconnected.frame(), isEmpty);
    }
  });

  test('left stick handles signed, unsigned, flat and deadzone boundaries', () {
    expect(const PadAxis(0, 255, 0).normalize(128).abs(), lessThan(.01));
    expect(const PadAxis(0, 255, 0).normalize(0), -1);
    expect(const PadAxis(0, 255, 0).normalize(255), 1);
    expect(const PadAxis(0, 0, 0).normalize(20), 0);
    expect(const PadAxis(-100, 100, 60).normalize(55), 0);
    final decoder = PadDecoder({
      0: const PadAxis(-100, 100, 0),
      1: const PadAxis(-100, 100, 0),
    });
    decoder.frame();
    decoder.update(3, 0, 49);
    expect(decoder.frame(), isEmpty);
    decoder.update(3, 0, 50);
    expect(decoder.frame(), {PadControl.right});
    decoder.update(3, 1, -90);
    expect(decoder.frame(), {PadControl.up});
    decoder.update(3, 0, -100);
    expect(decoder.frame(), {PadControl.left});
  });

  test('hat and button merge without premature release', () {
    final decoder = PadDecoder(ranges)..frame();
    decoder.update(1, 0x222, 1);
    decoder.update(3, 0x10, -1);
    expect(decoder.frame(), {PadControl.left});
    decoder.update(1, 0x222, 0);
    expect(decoder.frame(), {PadControl.left});
    decoder.update(3, 0x10, 0);
    expect(decoder.frame(), isEmpty);
  });

  test('every D-pad and hat direction decodes', () {
    for (final (button, axis, value, control) in [
      (0x220, 0x11, -1, PadControl.up),
      (0x221, 0x11, 1, PadControl.down),
      (0x222, 0x10, -1, PadControl.left),
      (0x223, 0x10, 1, PadControl.right),
    ]) {
      final decoder = PadDecoder(ranges)..frame();
      decoder.update(1, button, 1);
      expect(decoder.frame(), {control});
      decoder.update(1, button, 0);
      expect(decoder.frame(), isEmpty);
      decoder.update(3, axis, value);
      expect(decoder.frame(), {control});
      decoder.update(3, axis, 0);
      expect(decoder.frame(), isEmpty);
    }
  });

  test('event ABI parses signed values and rejects partial frames', () {
    for (final bytes in [4, 8]) {
      final data = ByteData(bytes * 2 + 8)
        ..setUint16(bytes * 2, 3, Endian.host)
        ..setUint16(bytes * 2 + 2, 0, Endian.host)
        ..setInt32(bytes * 2 + 4, -32768, Endian.host);
      expect(parsePadEvent(data.buffer.asUint8List(), wordBytes: bytes), (
        3,
        0,
        -32768,
      ));
    }
    expect(parsePadEvent(Uint8List(23)), isNull);
  });
}
