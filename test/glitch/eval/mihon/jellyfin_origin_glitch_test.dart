import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/glitch/eval/mihon/jellyfin_origin_glitch.dart';
import 'package:mangayomi/models/source.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'approval accepts self-hosted origins without credentials or queries',
    () {
      for (final entry in {
        'https://a.invalid/path': 'https://a.invalid',
        'http://192.168.0.10:8096/jellyfin': 'http://192.168.0.10:8096',
        'https://nas.local:8920': 'https://nas.local:8920',
        'http://nas:8096': 'http://nas:8096',
      }.entries) {
        expect(jellyfinOriginGlitch(entry.key), entry.value);
      }
      for (final value in [
        'ftp://a.invalid',
        'a.invalid',
        'https://user@a.invalid',
        'https://a.invalid?q=x',
        'https://a.invalid#x',
      ]) {
        expect(
          () => jellyfinOriginGlitch(value),
          throwsA(isA<JellyfinApprovalFailureGlitch>()),
        );
      }
      final source = Source(id: 452)..originApprovalGlitch = 'synthetic';
      expect(Source.fromJson(source.toJson()).originApprovalGlitch, isNull);
    },
  );
}
