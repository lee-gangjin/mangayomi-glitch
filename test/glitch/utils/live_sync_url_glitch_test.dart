import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/services/live_sync/codec_glitch.dart';
import 'package:mangayomi/utils/extensions/string_extensions.dart';

import '../services/live_sync/hitomi_url_glitch.dart';

void main() {
  test(
    'provided Hitomi URL preserves authority and drops only the fragment',
    () {
      final absolute = hitomiProvidedGlitch.split('#').first;
      final relative = absolute.replaceFirst('https://hitomi.la', '');
      for (final prefix in ['', 'https://hitomi.la']) {
        final expected = '$prefix$relative';
        for (final raw in [hitomiProvidedGlitch, hitomiRawGlitch]) {
          final path = raw.replaceFirst('https://hitomi.la', '');
          for (final fragment in ['', '#1']) {
            final input = '$prefix${path.split('#').first}$fragment';
            expect(serverLiveSyncURLGlitch(input), expected);
            expect(
              serverLiveSyncURLGlitch(normalizeLiveSyncURLGlitch(input)),
              expected,
            );
          }
        }
      }
      expect(absolute, isNot(relative));
      expect(hitomiProvidedGlitch.getUrlWithoutDomain, '$relative#1');
      expect(hitomiRawGlitch.getUrlWithoutDomain, contains('#1'));
      expect(
        serverLiveSyncURLGlitch('/a%2Fb'),
        isNot(serverLiveSyncURLGlitch('/a/b')),
      );
      expect(
        serverLiveSyncURLGlitch(absolute.replaceFirst('4381731', '4381732')),
        isNot(absolute),
      );
    },
  );
}
