import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/eval/mihon/service.dart';

// GLITCH
void main() {
  for (final entry in <String, (String?, String)>{
    'memo only': ('|mangayomi-memo|new', '/work|mangayomi-memo|new'),
    'missing URL': (null, '/work|mangayomi-memo|old'),
    'blank URL': ('  ', '/work|mangayomi-memo|old'),
    'canonical URL': ('/canonical', '/canonical'),
    'canonical URL with memo': (
      '/canonical|mangayomi-memo|new',
      '/canonical|mangayomi-memo|new',
    ),
  }.entries) {
    // GLITCH
    test('detail preserves a usable URL for ${entry.key}', () {
      final first = resolveMihonDetailUrl(
        '/work|mangayomi-memo|old',
        entry.value.$1,
      );
      expect(first, entry.value.$2);
      expect(resolveMihonDetailUrl(first, entry.value.$1), entry.value.$2);
    });
  }
}
