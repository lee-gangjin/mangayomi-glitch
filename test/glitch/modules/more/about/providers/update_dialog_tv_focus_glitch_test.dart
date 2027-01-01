import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/modules/widgets/text_field_focus_glitch.dart';
import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/l10n/l10n_delegates.dart';
import 'package:mangayomi/modules/more/about/providers/check_for_update.dart';
import 'package:mangayomi/modules/more/about/providers/download_file_screen.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  tearDown(() => debugIsTvOverride = null);

  Future<AppLocalizations> pumpDialog(WidgetTester tester) async {
    late BuildContext context;
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => TvTextKeysGlitch(child: child!),
          home: Scaffold(
            body: Builder(
              builder: (c) {
                context = c;
                return const SizedBox();
              },
            ),
          ),
        ),
      ),
    );
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => DownloadFileScreen(
        currentVersion: '0.6.0',
        androidAbis: const ['arm64-v8a'],
        updateAvailable: const UpdateInfo(
          version: '0.7.0',
          notes: '- one\n- two\n- three',
          pageUrl: 'https://example.org',
          assets: [UpdateAsset('https://example.org/x-arm64-v8a.apk')],
        ),
      ),
    );
    await tester.pumpAndSettle();
    return AppLocalizations.of(
      tester.element(find.byType(DownloadFileScreen)),
    )!;
  }

  bool focusedOn(WidgetTester tester, String label) =>
      Focus.of(tester.element(find.text(label))) == primaryFocus;

  Future<void> press(WidgetTester tester, LogicalKeyboardKey key) async {
    await tester.sendKeyEvent(key);
    await tester.pump();
  }

  testWidgets(
    'on TV the d-pad lands on Download and moves between the buttons',
    (tester) async {
      debugIsTvOverride = true;
      final l10n = await pumpDialog(tester);
      expect(focusedOn(tester, l10n.download), isTrue);

      await press(tester, LogicalKeyboardKey.arrowLeft);
      expect(focusedOn(tester, l10n.update_later), isTrue);
      await press(tester, LogicalKeyboardKey.arrowUp);
      expect(focusedOn(tester, l10n.update_later), isTrue);
      await press(tester, LogicalKeyboardKey.arrowRight);
      expect(focusedOn(tester, l10n.download), isTrue);
      await press(tester, LogicalKeyboardKey.arrowUp);
      expect(primaryFocus?.debugLabel, isNot('SelectableRegion'));
      expect(focusedOn(tester, l10n.download), isTrue);

      await press(tester, LogicalKeyboardKey.select);
      expect(find.text(l10n.update_downloading), findsOneWidget);
    },
  );

  testWidgets('off TV the notes stay selectable', (tester) async {
    debugIsTvOverride = false;
    final l10n = await pumpDialog(tester);
    expect(focusedOn(tester, l10n.download), isFalse);
    await press(tester, LogicalKeyboardKey.arrowDown);
    expect(primaryFocus?.debugLabel, 'SelectableRegion');
  });
}
