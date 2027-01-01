import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/l10n/l10n_delegates.dart';
import 'package:mangayomi/modules/reader_common/widgets/tap_layout_row_glitch.dart';
import 'package:shiori/shiori.dart';

void main() {
  testWidgets('novel choices match manga values and labels except disabled', (
    tester,
  ) async {
    List<ShioriChoice<int>>? manga;
    for (final disabled in [true, false]) {
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: TapLayoutRowGlitch(
              value: 6,
              includeDisabled: disabled,
              onChanged: (_) {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final row = tester.widget<ShioriValueRow<int>>(
        find.byType(ShioriValueRow<int>),
      );
      if (disabled) {
        manga = row.options;
        expect(manga.map((o) => o.value), [0, 1, 2, 3, 4, 5, 6]);
      } else {
        expect(
          row.options.map((o) => (o.value, o.label, o.icon)),
          manga!
              .where((o) => o.value != 5)
              .map((o) => (o.value, o.label, o.icon)),
        );
      }
    }
  });
}
