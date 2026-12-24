import 'dart:ui';
import 'dart:isolate';

import 'package:mangayomi/glitch/eval/mihon/failure_glitch.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/glitch/utils/locale_glitch.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/repositories/settings_repository.dart';

import '../repositories/download_queue_database_glitch.dart';

void main() {
  final database = DownloadQueueDatabaseGlitch();

  void app(String? language) {
    database.isar.writeTxnSync(
      () => database.isar.settings.putSync(
        Settings(id: 227)
          ..locale = language == null
              ? null
              : L10nLocale(languageCode: language, countryCode: ''),
      ),
    );
    settingsRepository.invalidate();
  }

  test('unsupported worker errors use the receiving app language', () async {
    app('ko');
    final error = await Isolate.run(
      () => MihonFailureGlitch.fromRuntime('unsupported synthetic operation'),
    );
    expect(error.toString(), startsWith('이 확장에서 지원하지 않는 기능입니다.'));
    app('en');
    expect(
      error.toString(),
      startsWith('This extension operation is not supported.'),
    );
  });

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
