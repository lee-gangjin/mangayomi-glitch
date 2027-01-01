import 'package:mangayomi/providers/chapter_number_notice_glitch.dart';
import 'package:mangayomi/services/live_sync/app_settings_glitch.dart';
import 'package:mangayomi/services/live_sync/settings_glitch.dart';

import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/modules/more/settings/chapter_number_notice_glitch.dart';

void main() {
  test('notice sync validates known values and ignores future settings', () {
    const key = 'client.hide_chapter_number_notice';
    expect(liveSyncSettingKeysGlitch, contains(key));
    expect(validLiveSyncSettingGlitch(key, true), isTrue);
    expect(validLiveSyncSettingGlitch(key, false), isTrue);
    for (final value in [null, 1, 'true', {}, []]) {
      expect(validLiveSyncSettingGlitch(key, value), isFalse);
    }
    expect(validLiveSyncSettingGlitch('client.future_setting', true), isFalse);
  });
  test(
    'malformed preference is repairable and failed writes preserve state',
    () async {
      final directory = Directory.systemTemp.createTempSync('chapter-notice');
      addTearDown(() => directory.deleteSync(recursive: true));
      final file = File('${directory.path}/glitch_chapter_number_notice.json');
      await file.writeAsString('{}');
      final container = ProviderContainer(
        overrides: [
          hideChapterNumberNoticeProviderGlitch.overrideWith(
            () =>
                HideChapterNumberNoticeGlitch(directory: () async => directory),
          ),
        ],
      );
      addTearDown(container.dispose);
      await expectLater(
        container.read(hideChapterNumberNoticeProviderGlitch.future),
        throwsFormatException,
      );
      final controller = container.read(
        hideChapterNumberNoticeProviderGlitch.notifier,
      );
      await controller.setHidden(true);
      await file.delete();
      await Directory(file.path).create();
      await expectLater(
        controller.setHidden(false),
        throwsA(isA<FileSystemException>()),
      );
      expect(container.read(hideChapterNumberNoticeProviderGlitch).value, true);
    },
  );
  testWidgets('switch persists and restores chapter notice preference', (
    tester,
  ) async {
    final directory = Directory.systemTemp.createTempSync('detail-visibility');
    addTearDown(() => directory.deleteSync(recursive: true));
    final container = ProviderContainer(
      overrides: [
        hideChapterNumberNoticeProviderGlitch.overrideWith(
          () => HideChapterNumberNoticeGlitch(directory: () async => directory),
        ),
      ],
    );
    addTearDown(container.dispose);
    await tester.runAsync(() async {
      expect(
        await container.read(hideChapterNumberNoticeProviderGlitch.future),
        false,
      );
    });
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          home: Scaffold(body: ChapterNumberNoticeTileGlitch()),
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
      container.invalidate(hideChapterNumberNoticeProviderGlitch);
      expect(
        await container.read(hideChapterNumberNoticeProviderGlitch.future),
        true,
      );
      await container
          .read(hideChapterNumberNoticeProviderGlitch.notifier)
          .setHidden(false);
      container.invalidate(hideChapterNumberNoticeProviderGlitch);
      expect(
        await container.read(hideChapterNumberNoticeProviderGlitch.future),
        false,
      );
    });
  });
}
