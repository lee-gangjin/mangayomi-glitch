import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/modules/widgets/cover_hero.dart';

void main() {
  test('clip cut follows how far the box sits above the bar', () {
    expect(clipCutGlitch(80, 100, 150), 0);
    expect(clipCutGlitch(80, -12.7, 237.1), closeTo(92.7, 1e-9));
    expect(clipCutGlitch(80, -300, 100), 100);
  });
}
