import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/services/fetch_sources_list.dart';

// GLITCH
void main() {
  test(
    'missing APK fails strict install and leaves optional metadata empty',
    () async {
      final source = Source()..id = 123;
      expect(await fetchFilterListMihon(source), isNull);
      expect(await fetchHeadersMihon(source), isEmpty);
      expect(await fetchPreferencesMihon(source), isNull);
      await expectLater(
        fetchHeadersMihon(source, strict: true),
        throwsStateError,
      );
    },
  );
}
