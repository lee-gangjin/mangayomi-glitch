import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/main.dart' as app;
import 'package:mangayomi/services/http/custom_extended_image_provider.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = null;

  test(
    'image connections are reused and network changes select a fresh client',
    () {
      final before = app.customDns;
      addTearDown(() => app.customDns = before);
      final first = imageHttpClientGlitch(showCloudFlareError: true);
      expect(imageHttpClientGlitch(showCloudFlareError: true), same(first));
      expect(
        imageHttpClientGlitch(showCloudFlareError: false),
        isNot(same(first)),
      );
      app.customDns = '127.0.0.2';
      expect(
        imageHttpClientGlitch(showCloudFlareError: true),
        isNot(same(first)),
      );
    },
  );
}
