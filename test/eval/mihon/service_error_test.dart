import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/eval/mihon/service.dart';
import 'package:mangayomi/models/source.dart';

// GLITCH
void main() {
  test('missing APK fails before a native call', () async {
    final service = MihonExtensionService(Source());
    addTearDown(service.dispose);
    await expectLater(service.getPopular(1), throwsStateError);
  });
}
