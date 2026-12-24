import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/glitch/eval/mihon/media_glitch.dart';

void main() {
  test('old temporary page URLs do not survive a cache refresh', () {
    expect(
      transientMihonGlitch(Uri.parse('http://localhost/image/${'a' * 64}')),
      isTrue,
    );
    expect(
      transientMihonGlitch(Uri.parse('https://example.org/1.png')),
      isFalse,
    );
    expect(transientMihonGlitch(Uri.parse('mihon-page://1/0/ab')), isTrue);
    expect(transientMihonGlitch(Uri.parse('/data/ab/1.png')), isTrue);
    expect(transientMihonGlitch(Uri.parse('')), isFalse);
  });
}
