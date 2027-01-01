import 'dart:async';
import 'dart:ffi' as ffi;
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

enum PadControl { up, down, left, right, confirm, back, playPause }

bool bitmapBit(String bitmap, int code, {int wordBits = 64}) {
  final words = bitmap.trim().split(RegExp(r'\s+')).reversed.toList();
  final index = code ~/ wordBits;
  if (index >= words.length) return false;
  final word = BigInt.tryParse(words[index], radix: 16) ?? BigInt.zero;
  return (word & (BigInt.one << (code % wordBits))) != BigInt.zero;
}

bool isGamepad(bool Function(int) key, bool Function(int) abs, bool relative) {
  if (relative) return false;
  for (var code = 1; code < 0x120; code++) {
    if (code != 167 && key(code)) return false;
  }
  for (var code = 0x140; code < 0x160; code++) {
    if (key(code)) return false;
  }
  return key(0x130) &&
      key(0x131) &&
      ((abs(0) && abs(1)) ||
          (abs(0x10) && abs(0x11)) ||
          (key(0x220) && key(0x221) && key(0x222) && key(0x223)));
}

class PadDevice {
  const PadDevice(this.path, this.identity, {required this.virtual});
  final String path;
  final String identity;
  final bool virtual;
}

bool virtualGamepad(
  String identity,
  String bus,
  String vendor,
  String product,
) =>
    (vendor == '28de' && product == '11ff') ||
    (identity.contains('/virtual/') &&
        !(bus == '0005' && identity.contains('/virtual/misc/uhid/')));

List<PadDevice> scanGamepads({String sysInput = '/sys/class/input'}) {
  final found = <PadDevice>[];
  try {
    for (final entry in Directory(sysInput).listSync()) {
      final name = entry.path.split('/').last;
      if (!RegExp(r'^event[0-9]+$').hasMatch(name)) continue;
      try {
        final base = '${entry.path}/device';
        final key = File('$base/capabilities/key').readAsStringSync();
        final abs = File('$base/capabilities/abs').readAsStringSync();
        final rel = File('$base/capabilities/rel').readAsStringSync();
        final bits = ffi.sizeOf<ffi.IntPtr>() * 8;
        if (!isGamepad(
          (code) => bitmapBit(key, code, wordBits: bits),
          (code) => bitmapBit(abs, code, wordBits: bits),
          RegExp(r'[1-9a-fA-F]').hasMatch(rel),
        )) {
          continue;
        }
        final identity = Directory(base).resolveSymbolicLinksSync();
        final vendor = File('$base/id/vendor').readAsStringSync().trim();
        final product = File('$base/id/product').readAsStringSync().trim();
        final bus = File('$base/id/bustype').readAsStringSync().trim();
        found.add(
          PadDevice(
            '/dev/input/$name',
            identity,
            virtual: virtualGamepad(identity, bus, vendor, product),
          ),
        );
      } on FileSystemException {
        continue;
      }
    }
  } on FileSystemException {
    return [];
  }
  found.sort((a, b) => a.path.compareTo(b.path));
  return found;
}

List<PadDevice> gamepadCandidates(List<PadDevice> devices) {
  final physical = devices.where((device) => !device.virtual).toList();
  return physical.isEmpty ? devices : physical;
}

class PadAxis {
  const PadAxis(this.minimum, this.maximum, this.flat);
  final int minimum, maximum, flat;

  double normalize(int value) {
    final span = maximum - minimum;
    if (span <= 0) return 0;
    final distance = value - (maximum + minimum) / 2;
    if (distance.abs() <= flat) return 0;
    return (distance * 2 / span).clamp(-1.0, 1.0);
  }
}

class PadDecoder {
  PadDecoder(this.ranges);
  final Map<int, PadAxis> ranges;
  final buttons = <int>{};
  final axes = <int, int>{};
  bool _armed = false;

  void update(int type, int code, int value) {
    if (type == 1 &&
        const [
          0x130,
          0x131,
          0x13b,
          0x220,
          0x221,
          0x222,
          0x223,
        ].contains(code)) {
      if (value == 0) {
        buttons.remove(code);
      } else if (value == 1) {
        buttons.add(code);
      }
    } else if (type == 3 && const [0, 1, 0x10, 0x11].contains(code)) {
      axes[code] = value;
    }
  }

  Set<PadControl> frame() {
    final held = <PadControl>{};
    const mapping = {
      0x130: PadControl.confirm,
      0x131: PadControl.back,
      0x13b: PadControl.playPause,
      0x220: PadControl.up,
      0x221: PadControl.down,
      0x222: PadControl.left,
      0x223: PadControl.right,
    };
    for (final code in buttons) {
      if (mapping[code] case final control?) held.add(control);
    }
    void direction(int x, int y) {
      if (x < 0) held.add(PadControl.left);
      if (x > 0) held.add(PadControl.right);
      if (y < 0) held.add(PadControl.up);
      if (y > 0) held.add(PadControl.down);
    }

    direction(axes[0x10] ?? 0, axes[0x11] ?? 0);
    double normalized(int code) =>
        axes[code] == null ? 0 : ranges[code]?.normalize(axes[code]!) ?? 0;
    final x = normalized(0), y = normalized(1);
    if (x.abs() >= y.abs()) {
      if (x.abs() >= 0.5) direction(x.sign.toInt(), 0);
    } else if (y.abs() >= 0.5) {
      direction(0, y.sign.toInt());
    }
    if (!_armed) {
      if (held.isEmpty) _armed = true;
      return {};
    }
    return held;
  }
}

(int, int, int)? parsePadEvent(Uint8List bytes, {int wordBytes = 8}) {
  if (bytes.length != wordBytes * 2 + 8) return null;
  final data = ByteData.sublistView(bytes);
  return (
    data.getUint16(wordBytes * 2, Endian.host),
    data.getUint16(wordBytes * 2 + 2, Endian.host),
    data.getInt32(wordBytes * 2 + 4, Endian.host),
  );
}

class _Libc {
  final lib = ffi.DynamicLibrary.process();
  late final open = lib
      .lookupFunction<
        ffi.Int32 Function(ffi.Pointer<Utf8>, ffi.Int32),
        int Function(ffi.Pointer<Utf8>, int)
      >('open');
  late final close = lib
      .lookupFunction<ffi.Int32 Function(ffi.Int32), int Function(int)>(
        'close',
      );
  late final read = lib
      .lookupFunction<
        ffi.IntPtr Function(ffi.Int32, ffi.Pointer<ffi.Uint8>, ffi.IntPtr),
        int Function(int, ffi.Pointer<ffi.Uint8>, int)
      >('read');
  late final ioctl = lib
      .lookupFunction<
        ffi.Int32 Function(ffi.Int32, ffi.UintPtr, ffi.Pointer<ffi.Uint8>),
        int Function(int, int, ffi.Pointer<ffi.Uint8>)
      >('ioctl');
  late final errno = lib
      .lookupFunction<
        ffi.Pointer<ffi.Int32> Function(),
        ffi.Pointer<ffi.Int32> Function()
      >('__errno_location');
}

int _readRequest(int number, int size) =>
    (2 << 30) | (size << 16) | (0x45 << 8) | number;

abstract class PadReader {
  PadDevice get device;
  bool poll(void Function(Set<PadControl>) emit);
  void close();
}

class _PadReader implements PadReader {
  _PadReader(this.libc, this.device, this.fd, this.decoder);
  final _Libc libc;
  @override
  final PadDevice device;
  final int fd;
  final PadDecoder decoder;
  final buffer = calloc<ffi.Uint8>(24);
  final eventSize = ffi.sizeOf<ffi.IntPtr>() * 2 + 8;

  static _PadReader? open(_Libc libc, PadDevice device) {
    final path = device.path.toNativeUtf8();
    final fd = libc.open(path, 0x800 | 0x80000 | 0x20000);
    calloc.free(path);
    if (fd < 0) return null;
    final buffer = calloc<ffi.Uint8>(96);
    var accepted = false;
    try {
      List<int>? bits(int type) {
        buffer.asTypedList(96).fillRange(0, 96, 0);
        if (libc.ioctl(fd, _readRequest(0x20 + type, 96), buffer) < 0) {
          return null;
        }
        return List.of(buffer.asTypedList(96));
      }

      final keys = bits(1), abs = bits(3), rel = bits(2);
      if (keys == null || abs == null || rel == null) return null;
      bool bit(List<int> bytes, int code) =>
          (bytes[code ~/ 8] & (1 << (code % 8))) != 0;
      if (!isGamepad(
        (code) => bit(keys, code),
        (code) => bit(abs, code),
        rel.any((b) => b != 0),
      )) {
        return null;
      }
      final ranges = <int, PadAxis>{};
      final values = <int, int>{};
      for (final axis in [0, 1, 0x10, 0x11]) {
        if (!bit(abs, axis)) continue;
        if (libc.ioctl(fd, _readRequest(0x40 + axis, 24), buffer) < 0) {
          return null;
        }
        final data = buffer.cast<ffi.Int32>();
        values[axis] = data[0];
        ranges[axis] = PadAxis(data[1], data[2], data[4]);
      }
      final decoder = PadDecoder(ranges)..axes.addAll(values);
      if (libc.ioctl(fd, _readRequest(0x18, 96), buffer) < 0) return null;
      for (final code in [0x130, 0x131, 0x13b, 0x220, 0x221, 0x222, 0x223]) {
        if (bit(buffer.asTypedList(96), code)) decoder.buttons.add(code);
      }
      decoder.frame();
      accepted = true;
      return _PadReader(libc, device, fd, decoder);
    } finally {
      calloc.free(buffer);
      if (!accepted) libc.close(fd);
    }
  }

  @override
  bool poll(void Function(Set<PadControl>) emit) {
    for (var count = 0; count < 256; count++) {
      final n = libc.read(fd, buffer, eventSize);
      if (n < 0) return libc.errno().value == 11 || libc.errno().value == 4;
      if (n != eventSize) return false;
      final (type, code, value) = parsePadEvent(
        buffer.asTypedList(eventSize),
        wordBytes: ffi.sizeOf<ffi.IntPtr>(),
      )!;
      if (type == 0 && code == 3) return false;
      decoder.update(type, code, value);
      if (type == 0 && code == 0) emit(decoder.frame());
    }
    return true;
  }

  @override
  void close() {
    libc.close(fd);
    calloc.free(buffer);
  }
}

class PadPump {
  PadPump({required this.scan, required this.open, required this.emit});
  final List<PadDevice> Function() scan;
  final PadReader? Function(PadDevice) open;
  final void Function(Set<PadControl>, bool) emit;
  PadReader? reader;
  var active = false, ticks = 0;
  Set<PadControl> previous = {};

  void _emit(Set<PadControl> held, {bool cancel = false}) {
    if (held.length == previous.length && held.containsAll(previous)) return;
    previous = held;
    emit(held, cancel);
  }

  void _drop() {
    reader?.close();
    reader = null;
    _emit({}, cancel: true);
  }

  void configure(bool enabled) {
    active = enabled;
    ticks = 0;
    _drop();
  }

  void tick() {
    if (!active) return;
    try {
      if (ticks++ % 250 == 0) {
        final candidates = gamepadCandidates(scan());
        if (reader != null &&
            !candidates.any(
              (d) =>
                  d.identity == reader!.device.identity &&
                  d.path == reader!.device.path,
            )) {
          _drop();
        }
        if (reader == null) {
          for (final device in candidates) {
            reader = open(device);
            if (reader != null) break;
          }
        }
      }
      if (reader != null && !reader!.poll(_emit)) _drop();
    } catch (_) {
      _drop();
    }
  }
}

void gamepadWorker(SendPort output) {
  final commands = ReceivePort();
  output.send(commands.sendPort);
  final libc = _Libc();
  Timer? timer;
  var epoch = 0;
  final pump = PadPump(
    scan: scanGamepads,
    open: (device) => _PadReader.open(libc, device),
    emit: (held, cancel) =>
        output.send((epoch, held.map((c) => c.index).toList(), cancel)),
  );
  commands.listen((message) {
    timer?.cancel();
    pump.configure(false);
    if (message == null) {
      commands.close();
      return;
    }
    final (generation, active) = message as (int, bool);
    epoch = generation;
    pump.configure(active);
    if (active) {
      timer = Timer.periodic(
        const Duration(milliseconds: 8),
        (_) => pump.tick(),
      );
    }
  });
}
