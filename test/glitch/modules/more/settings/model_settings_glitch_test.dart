import 'package:flutter/services.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mangayomi/glitch/modules/manga/reader/upscale_glitch.dart';
import 'package:mangayomi/glitch/services/upscale/model_store_glitch.dart';
import 'package:shiori/shiori.dart';

class _Stored extends MangaUpscaleSettingGlitch {
  @override
  Future<MangaUpscaleModeGlitch> build() async =>
      MangaUpscaleModeGlitch.janaiSpan;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    final loader = FontLoader('OpenDyslexic')
      ..addFont(
        rootBundle.load('assets/fonts/OpenDyslexic/OpenDyslexic-Regular.otf'),
      );
    await loader.load();
    final icons =
        FontLoader(
          'packages/${Symbols.download_rounded.fontPackage}/${Symbols.download_rounded.fontFamily}',
        )..addFont(
          rootBundle.load(
            'packages/material_symbols_icons/lib/fonts/MaterialSymbolsRounded.ttf',
          ),
        );
    await icons.load();
  });

  testWidgets(
    'uninstalled saved selection shows its state but cannot be picked',
    (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            mangaUpscaleProviderGlitch.overrideWith(_Stored.new),
            installedUpscaleModelsProviderGlitch.overrideWith(
              (ref) async => {1},
            ),
          ],
          child: const MaterialApp(
            home: Scaffold(body: MangaUpscaleTileGlitch()),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Not downloaded'), findsOneWidget);
      await tester.tap(find.text('Manga upscale'));
      await tester.pumpAndSettle();
      expect(find.text('waifu2x'), findsOneWidget);
      expect(find.text('Real-CUGAN'), findsNothing);
      expect(find.text('JaNai (SPAN)'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
