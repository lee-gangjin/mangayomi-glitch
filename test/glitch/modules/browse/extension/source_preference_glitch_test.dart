import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/eval/model/source_preference.dart';
import 'package:mangayomi/glitch/services/live_sync/extension_preferences_glitch.dart';
import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/modules/browse/extension/widgets/source_preference_widget.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

void main() {
  testWidgets(
    'an empty library list stays disabled and a secret stays masked',
    (tester) async {
      final secret = SourcePreference(
        key: 'api_key',
        editTextPreference: EditTextPreference(title: 'Key', value: 'fixture'),
      );
      final library = SourcePreference(
        key: 'library_pref',
        listPreference: ListPreference(title: 'Library', entries: []),
      );
      expect(extensionPreferenceValueGlitch(secret), isNull);
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: SourcePreferenceWidget(
              source: Source()..sourceCodeLanguage = SourceCodeLanguage.mihon,
              sourcePreference: [library, secret],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<ShioriSettingRow>(
              find.widgetWithText(ShioriSettingRow, 'Library'),
            )
            .enabled,
        isFalse,
      );
      await tester.tap(find.text('Key'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(find.byType(TextField)).obscureText,
        isTrue,
      );
      expect(library.listPreference!.valueIndex, isNull);
    },
  );
}
