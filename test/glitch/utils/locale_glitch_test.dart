import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/glitch/utils/locale_glitch.dart';
import 'package:mangayomi/models/settings.dart';

import '../repositories/download_queue_database_glitch.dart';

void main() {
  final database = DownloadQueueDatabaseGlitch();

  void app(String? language) => database.isar.writeTxnSync(
    () => database.isar.settings.putSync(
      Settings(id: 227)
        ..locale = language == null
            ? null
            : L10nLocale(languageCode: language, countryCode: ''),
    ),
  );

  test('the app language decides, the device language only when unset', () {
    app(null);
    expect(
      appKoGlitch,
      PlatformDispatcher.instance.locale.languageCode == 'ko',
    );
    app('en');
    expect(appKoGlitch, isFalse);
    app('ko');
    expect(appKoGlitch, isTrue);
  });
}
