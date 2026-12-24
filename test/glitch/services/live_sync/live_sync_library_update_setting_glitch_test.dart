import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/glitch/services/library_update_concurrency_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/app_settings_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/settings_glitch.dart';

void main() {
  test('library_update is a glitch setting key with a validated shape', () {
    expect(liveSyncSettingKeysGlitch, contains('library_update'));
    expect(liveSyncSettingGroupGlitch('library_update'), 'library_update');
    expect(
      validLiveSyncSettingGlitch(
        'library_update',
        const LibraryUpdateConfigGlitch().toJson(),
      ),
      isTrue,
    );
    expect(
      validLiveSyncSettingGlitch('library_update', {
        'concurrency': 5,
        'per_source': 3,
      }),
      isTrue,
    );
    for (final bad in [
      {'concurrency': 6, 'per_source': 2},
      {'concurrency': 3, 'per_source': 11},
      {'concurrency': 3, 'per_source': 0},
      {'concurrency': 3},
      {'concurrency': 3, 'per_source': 2, 'extra': 1},
      {'concurrency': '3', 'per_source': 2},
      3,
    ]) {
      expect(validLiveSyncSettingGlitch('library_update', bad), isFalse);
    }
  });

  test(
    'refresh on open is stored with the config and synced under its own key',
    () async {
      final dir = Directory.systemTemp.createTempSync(
        'library_refresh_on_open',
      );
      addTearDown(() => dir.deleteSync(recursive: true));
      final store = LibraryUpdateConfigStoreGlitch(() async => dir);
      expect((await store.load()).refreshOnOpen, isFalse);
      await store.save(const LibraryUpdateConfigGlitch(refreshOnOpen: true));
      expect((await store.load()).refreshOnOpen, isTrue);
      expect(
        validLiveSyncSettingGlitch(
          'library_update',
          const LibraryUpdateConfigGlitch(refreshOnOpen: true).toJson(),
        ),
        isTrue,
      );
      const key = 'client.library_update_refresh_on_open';
      expect(liveSyncSettingKeysGlitch, contains(key));
      expect(validLiveSyncSettingGlitch(key, true), isTrue);
      expect(validLiveSyncSettingGlitch(key, 1), isFalse);
    },
  );
}
