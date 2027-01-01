import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/services/gamepad/settings.dart';
import 'package:mangayomi/modules/more/settings/general/gamepad_setting.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mangayomi/modules/more/data_and_storage/providers/glitch_settings_backup_glitch.dart';
import 'package:mangayomi/services/live_sync/app_settings_glitch.dart';
import 'package:mangayomi/l10n/generated/app_localizations_en.dart';
import 'package:mangayomi/l10n/generated/app_localizations_ko.dart';
import 'package:mangayomi/modules/more/settings/settings_search.dart';

import 'harness.dart';

void main() {
  setUp(isolateGamepadHarness);
  test('direct input is off for absent or invalid local options', () async {
    final original = GamepadSettings.store.file;
    final dir = Directory.systemTemp.createTempSync('pad-settings-');
    final file = File('${dir.path}/linux_gamepad');
    GamepadSettings.store.file = () async => file;
    addTearDown(() {
      GamepadSettings.store.file = original;
      dir.deleteSync(recursive: true);
    });
    expect(await GamepadSettings.store.read(), isFalse);
    file.writeAsStringSync('invalid');
    expect(await GamepadSettings.store.read(), isFalse);
    await GamepadSettings.store.save(true);
    expect(await GamepadSettings.store.read(), isTrue);
    expect(await backupGlitchSettingsGlitch(() async => dir), isEmpty);
    expect(validLiveSyncSettingGlitch('linux_gamepad', true), isFalse);
    expect(validLiveSyncSettingGlitch('client.linux_gamepad', true), isFalse);
    await GamepadSettings.store.save(false);
    expect(await GamepadSettings.store.read(), isFalse);
  });
  testWidgets(
    'option is shown only on Linux with its name and no explanation',
    (tester) async {
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: GamepadSetting())),
      );
      expect(
        find.text('Direct gamepad input'),
        Platform.isLinux ? findsOneWidget : findsNothing,
      );
    },
  );
  test('search exposes the local option only on Linux in both languages', () {
    for (final l in [AppLocalizationsEn(), AppLocalizationsKo()]) {
      final hits = searchSettings(
        l.localeName == 'ko' ? '게임패드 직접 입력' : 'Direct gamepad input',
        l,
      );
      if (Platform.isLinux) {
        expect(hits.single.route, '/general');
        expect(hits.single.section(l), '${l.general} › ${l.other}');
      } else {
        expect(hits, isEmpty);
      }
    }
  });
}
