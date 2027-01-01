import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/utils/enum_map.dart';

enum _Mode { first, second }

void main() {
  test('local enum codec preserves forgiving IDs and drops unknown values', () {
    expect(decodeEnumMapGlitch([], _Mode.values), isEmpty);
    expect(
      decodeEnumMapGlitch({
        '01': 'first',
        '-2': 'second',
        'x': 'first',
        '3': 'unknown',
        '4': 1,
      }, _Mode.values),
      {1: _Mode.first, -2: _Mode.second},
    );
    expect(encodeEnumMapGlitch({1: _Mode.first, -2: _Mode.second}), {
      '1': 'first',
      '-2': 'second',
    });
  });
}
