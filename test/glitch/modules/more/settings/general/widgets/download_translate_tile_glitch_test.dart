import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/modules/more/settings/general/widgets/download_translate_tile_glitch.dart';
import 'package:mangayomi/providers/download_translate_setting_glitch.dart';
import 'package:mangayomi/services/translate/page_translate_glitch.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

class _Translate extends PageTranslateNotifierGlitch {
  _Translate(this.value);
  final PageTranslateSettingGlitch value;
  @override
  Future<PageTranslateSettingGlitch> build() async => value;
}

class _On extends DownloadTranslateSettingNotifierGlitch {
  @override
  Future<bool> build() async => true;
}

void main() {
  for (final translator in ['platform', 'assistant', 'openai']) {
    testWidgets('the switch is enabled unless the translator is the default '
        '($translator)', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            pageTranslateProviderGlitch.overrideWith(
              () => _Translate(
                PageTranslateSettingGlitch(
                  enabled: true,
                  translator: translator,
                ),
              ),
            ),
            downloadTranslateSettingProviderGlitch.overrideWith(_On.new),
          ],
          child: const MaterialApp(
            home: Scaffold(body: DownloadTranslateTileGlitch()),
          ),
        ),
      );
      await tester.pump();
      final row = tester.widget<ShioriSwitchRow>(
        find.byKey(const ValueKey('glitch-download-translate')),
      );
      expect(row.value, isTrue);
      expect(row.onChanged, translator == 'platform' ? isNull : isNotNull);
    });
  }
}
