import 'package:mangayomi/services/gamepad/evdev.dart';

class FakePad implements PadReader {
  FakePad(this.device, {bool held = false}) : decoder = PadDecoder({}) {
    if (held) decoder.update(1, 0x130, 1);
    decoder.frame();
  }
  @override
  final PadDevice device;
  final PadDecoder decoder;
  final frames = <List<(int, int, int)>>[];
  var closed = false, connected = true;

  @override
  bool poll(void Function(Set<PadControl>) emit) {
    if (!connected) return false;
    for (final frame in frames) {
      for (final (type, code, value) in frame) {
        decoder.update(type, code, value);
      }
      emit(decoder.frame());
    }
    frames.clear();
    return true;
  }

  @override
  void close() => closed = true;
}
