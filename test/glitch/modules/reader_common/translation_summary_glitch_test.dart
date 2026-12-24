import 'dart:io';

import 'package:bot_toast/bot_toast.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/glitch/services/translate/ai_api_glitch.dart';
import 'package:mangayomi/glitch/services/translate/page_translate_glitch.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';
import 'package:mangayomi/glitch/modules/reader_common/translation_summary_glitch.dart';

class _FailedPaths extends PathProviderPlatform {
  @override
  Future<String?> getApplicationSupportPath() async {
    throw const FileSystemException('fixture read failure');
  }
}

void main() {
  for (final novel in [false, true]) {
    for (final platform in [true, false]) {
      testWidgets('summary lookup with Default=$platform, novel=$novel', (
        tester,
      ) async {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              effectivePageTranslateProviderGlitch(7).overrideWithValue(
                AsyncData(
                  PageTranslateSettingGlitch(
                    translator: platform
                        ? PageTranslateSettingGlitch.translatorPlatform
                        : 'openai',
                    compatible: !platform,
                    consistencySummary: true,
                  ),
                ),
              ),
            ],
            child: MaterialApp(
              home: Scaffold(
                body: TranslationSummaryTileGlitch(
                  chapter: Chapter(id: 42, mangaId: 7, name: 'fixture'),
                  novel: novel,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        if (platform) {
          expect(find.text('View current summary'), findsNothing);
          return;
        }
        expect(
          tester
              .widget<ShioriSettingRow>(find.byType(ShioriSettingRow))
              .enabled,
          isFalse,
        );
        await tester.tap(find.text('View current summary'));
        await tester.pumpAndSettle();
        expect(find.byType(TranslationSummaryBodyGlitch), findsNothing);
      });
    }
  }
  testWidgets('lookup failure is reported instead of an empty summary', (
    tester,
  ) async {
    final oldPaths = PathProviderPlatform.instance;
    final oldFile = aiApiSettingGlitch.file;
    aiApiSettingGlitch.file = () async =>
        throw const FileSystemException('missing fixture settings');
    await tester.runAsync(aiApiSettingGlitch.load);
    final paths = _FailedPaths();
    PathProviderPlatform.instance = paths;
    aiApiPresetKeyGlitch('openai', 'fixture');
    addTearDown(() {
      PathProviderPlatform.instance = oldPaths;
      aiApiSettingGlitch.file = oldFile;
      aiApiPresetKeyGlitch(null);
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          effectivePageTranslateProviderGlitch(7).overrideWithValue(
            const AsyncData(
              PageTranslateSettingGlitch(
                translator: 'openai',
                consistencySummary: true,
              ),
            ),
          ),
        ],
        child: MaterialApp(
          builder: BotToastInit(),
          home: Scaffold(
            body: TranslationSummaryTileGlitch(
              chapter: Chapter(id: 42, mangaId: 7, name: 'fixture'),
              page: 24,
            ),
          ),
        ),
      ),
    );
    await tester.runAsync(() async {
      await tester.tap(find.text('View current summary'));
      await Future<void>.delayed(Duration.zero);
    });
    await tester.pumpAndSettle();
    expect(find.text('Could not load summary.'), findsOneWidget);
    expect(find.text('No saved summary.'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(seconds: 7));
  });
}
