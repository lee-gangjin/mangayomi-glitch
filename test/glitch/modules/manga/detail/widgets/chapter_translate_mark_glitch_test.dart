import 'package:mangayomi/glitch/services/translate/ai_api_glitch.dart';

import 'dart:io';

import 'package:flex_color_scheme/flex_color_scheme.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/glitch/modules/manga/detail/widgets/chapter_translate_mark_glitch.dart';
import 'package:mangayomi/glitch/services/translate/download_translate_glitch.dart';
import 'package:mangayomi/glitch/services/translate/page_translate_glitch.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shiori/shiori.dart';

class _Paths extends PathProviderPlatform {
  _Paths(this.path);
  final String path;
  @override
  Future<String?> getApplicationSupportPath() async => path;
}

class _Setting extends PageTranslateNotifierGlitch {
  @override
  Future<PageTranslateSettingGlitch> build() async =>
      const PageTranslateSettingGlitch(
        enabled: true,
        ocr: PageTranslateSettingGlitch.ocrDevice,
        translator: 'openai',
        target: 'ko',
      );
}

class _English extends L10nLocaleState {
  @override
  Locale build() => const Locale('en');
}

void main() {
  testWidgets('a chapter shows translated, failed or translating from the '
      'marker set and the runner state', (tester) async {
    aiApiPresetKeyGlitch('openai', 'fixture');
    addTearDown(() => aiApiPresetKeyGlitch(null));
    final directory = Directory.systemTemp.createTempSync('translate-mark');
    final previousPaths = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _Paths(directory.path);
    addTearDown(() {
      PathProviderPlatform.instance = previousPaths;
      downloadTranslateStatesGlitch.value = const {};
      directory.deleteSync(recursive: true);
    });
    final manga = Manga.fromJson({
      'id': 7,
      'favorite': true,
      'name': 'Work',
      'source': 'Src',
      'lang': 'ja',
      'status': 0,
      'itemType': 0,
    });
    final chapters = [
      for (final id in [3, 4]) Chapter(id: id, mangaId: 7, name: 'Ch $id'),
    ];
    Future<void> mark(int id) async {
      await (await downloadTranslationMarkerGlitch(
        id,
        source: 'ja',
        target: 'ko',
        ocr: PageTranslateSettingGlitch.ocrDevice,
        assistant: await downloadTranslationContextGlitch(
          const PageTranslateSettingGlitch(
            translator: 'openai',
            ocr: PageTranslateSettingGlitch.ocrDevice,
          ),
        ),
      )).create(recursive: true);
      downloadTranslationMarkedGlitch.value++;
    }

    await tester.runAsync(() => mark(3));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          pageTranslateProviderGlitch.overrideWith(_Setting.new),
          l10nLocaleStateProvider.overrideWith(_English.new),
        ],
        child: MaterialApp(
          theme: buildShioriTheme(
            brightness: Brightness.light,
            colors: FlexColor.schemesList[2].light,
            tintSurfaces: false,
            blendLevel: 10,
            density: ShioriDensity.phone,
          ),
          home: Scaffold(
            body: Column(
              children: [
                for (final chapter in chapters)
                  ChapterTranslateMarkGlitch(chapter: chapter, manga: manga),
              ],
            ),
          ),
        ),
      ),
    );
    Future<void> settle() async {
      for (var i = 0; i < 20; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump();
      }
    }

    await settle();
    expect(find.bySemanticsLabel('Translated'), findsOneWidget);
    expect(find.byIcon(Symbols.translate_rounded), findsOneWidget);

    downloadTranslateStateGlitch(4, DownloadTranslateStateGlitch.failed);
    await tester.pump();
    expect(find.bySemanticsLabel('Translation failed'), findsOneWidget);
    downloadTranslateStateGlitch(4, DownloadTranslateStateGlitch.running);
    await tester.pump();
    expect(find.bySemanticsLabel('Translating'), findsOneWidget);
    expect(find.textContaining('/'), findsNothing);
    final rebuilt = <int?>[];
    debugOnRebuildDirtyWidget = (element, _) {
      final widget = element.widget;
      if (widget is ChapterTranslateMarkGlitch) rebuilt.add(widget.chapter.id);
    };
    addTearDown(() => debugOnRebuildDirtyWidget = null);
    downloadTranslateStateGlitch(
      4,
      DownloadTranslateStateGlitch.running,
      done: 12,
      total: 63,
    );
    await tester.pump();
    debugOnRebuildDirtyWidget = null;
    expect(rebuilt, [4]);
    expect(find.text(' 12/63'), findsOneWidget);
    downloadTranslateStateGlitch(4, DownloadTranslateStateGlitch.failed);
    await tester.pump();
    expect(find.text(' 12/63'), findsNothing);

    await tester.runAsync(() => mark(4));
    downloadTranslateStateGlitch(4, null);
    await settle();
    expect(find.bySemanticsLabel('Translated'), findsNWidgets(2));
    expect(find.bySemanticsLabel('Translating'), findsNothing);
  });
}
