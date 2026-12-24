import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/glitch/services/file_setting_glitch.dart';

final unfoldedMarginProviderGlitch =
    AsyncNotifierProvider<UnfoldedMarginNotifierGlitch, int>(
      UnfoldedMarginNotifierGlitch.new,
    );

class UnfoldedMarginNotifierGlitch extends AsyncNotifier<int>
    with SerialWritesGlitch<int> {
  static const max = 50;
  final _store = FileSettingGlitch<int>(
    'glitch_unfolded_reader_margin',
    0,
    (text) => int.parse(text).clamp(0, max),
  );

  @override
  Future<int> build() => _store.read();

  Future<void> set(int value) {
    RangeError.checkValueInInterval(value, 0, max, 'value');
    return writeGlitch(() => _store.save(value));
  }
}
