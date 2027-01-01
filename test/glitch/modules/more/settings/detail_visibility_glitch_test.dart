import 'package:mangayomi/providers/detail_visibility.dart';
import 'package:mangayomi/services/live_sync/app_settings_glitch.dart';
import 'package:mangayomi/services/live_sync/settings_glitch.dart';

import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/modules/more/settings/detail_visibility_glitch.dart';

void main() {
  test('detail visibility sync accepts only booleans', () {
    const key = 'hide_recommendations_and_related';
    expect(liveSyncSettingKeysGlitch, contains(key));
    expect(liveSyncSettingGroupGlitch(key), key);
    for (final value in [true, false]) {
      expect(validLiveSyncSettingGlitch(key, value), isTrue);
    }
    for (final value in [null, 'true', 1, <String, dynamic>{}]) {
      expect(validLiveSyncSettingGlitch(key, value), isFalse);
    }
  });
  testWidgets('switch persists and restores discovery visibility', (
    tester,
  ) async {
    final directory = Directory.systemTemp.createTempSync('detail-visibility');
    addTearDown(() => directory.deleteSync(recursive: true));
    final container = ProviderContainer(
      overrides: [
        hideDetailDiscoveryGlitchProvider.overrideWith(
          () => HideDetailDiscoveryGlitch(directory: () async => directory),
        ),
      ],
    );
    addTearDown(container.dispose);
    await tester.runAsync(() async {
      expect(
        await container.read(hideDetailDiscoveryGlitchProvider.future),
        false,
      );
    });
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          home: Scaffold(body: DetailVisibilityTileGlitch()),
        ),
      ),
    );
    expect(
      tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value,
      false,
    );
    await tester.runAsync(() async {
      final tile = tester.widget<SwitchListTile>(find.byType(SwitchListTile));
      await (tile.onChanged! as Future<void> Function(bool))(true);
    });
    await tester.pump();
    expect(
      tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value,
      true,
    );
    await tester.runAsync(() async {
      container.invalidate(hideDetailDiscoveryGlitchProvider);
      expect(
        await container.read(hideDetailDiscoveryGlitchProvider.future),
        true,
      );
      await container
          .read(hideDetailDiscoveryGlitchProvider.notifier)
          .setHidden(false);
      container.invalidate(hideDetailDiscoveryGlitchProvider);
      expect(
        await container.read(hideDetailDiscoveryGlitchProvider.future),
        false,
      );
    });
  });
}
