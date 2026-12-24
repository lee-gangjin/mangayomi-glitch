import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/glitch/services/live_sync/settings_glitch.dart';

void main() {
  late Directory directory;
  late File file;
  setUp(() {
    directory = Directory.systemTemp.createTempSync('live_selection');
    file = File('${directory.path}/glitch_live_sync_settings.json');
  });
  tearDown(() => directory.deleteSync(recursive: true));

  ProviderContainer container() {
    final container = ProviderContainer(
      overrides: [
        liveSyncSettingsFileProviderGlitch.overrideWithValue(
          Future.value(file),
        ),
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  Future<Set<String>> load() =>
      container().read(liveSyncSettingsProviderGlitch.future);

  test(
    'removed keys in the disabled list are ignored, known choices kept',
    () async {
      file.writeAsStringSync(
        jsonEncode({
          'disabled': ['background_download', 'bogus', 'sni_fragmentation'],
        }),
      );
      expect(
        await load(),
        liveSyncSettingKeysGlitch.difference({
          'sni_fragmentation',
          ...liveSyncOptInKeysGlitch,
        }),
      );
    },
  );

  test(
    'an enabled list keeps only the known keys, later keys stay on',
    () async {
      file.writeAsStringSync(
        jsonEncode(['sni_fragmentation', 'background_download', 7]),
      );
      final later = liveSyncSettingKeysGlitch.difference({
        ...liveSyncListFormatKeysGlitch,
        ...liveSyncOptInKeysGlitch,
      });
      expect(later, containsAll(['ai_api', 'assistant', 'page_translate']));
      expect(await load(), {'sni_fragmentation', ...later});
    },
  );

  test('an unreadable file selects nothing instead of failing', () async {
    file.writeAsStringSync('not json');
    expect(await load(), isEmpty);
    file.writeAsStringSync(
      jsonEncode({
        'enabled': ['reader_keys'],
      }),
    );
    expect(await load(), isEmpty);
  });

  test('saving rewrites the file without unknown keys', () async {
    file.writeAsStringSync(
      jsonEncode({
        'disabled': ['background_download', 'reader_keys'],
      }),
    );
    final c = container();
    await c.read(liveSyncSettingsProviderGlitch.future);
    await c
        .read(liveSyncSettingsProviderGlitch.notifier)
        .select('sni_fragmentation', false);
    expect(jsonDecode(file.readAsStringSync()), {
      'disabled': ['reader_keys', 'sni_fragmentation'],
    });
  });

  test(
    'extension cookies stay off until chosen and survive a reload',
    () async {
      expect(await load(), isNot(contains('extension_cookies')));
      final c = container();
      await c.read(liveSyncSettingsProviderGlitch.future);
      final notifier = c.read(liveSyncSettingsProviderGlitch.notifier);
      await notifier.select('extension_cookies', true);
      expect(await load(), contains('extension_cookies'));
      await notifier.select('extension_cookies', false);
      expect(await load(), isNot(contains('extension_cookies')));
    },
  );
}
