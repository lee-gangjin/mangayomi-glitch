import 'package:mangayomi/l10n/l10n_delegates.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/glitch/modules/anime/widgets/player_settings_tabs_glitch.dart';

void main() {
  for (final expanded in [false, true]) {
    testWidgets('player settings separate Glitch options (TV=$expanded)', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(360, 480));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('ko'),
            home: Scaffold(
              body: Center(
                child: SizedBox(
                  width: 340,
                  height: expanded ? 400 : null,
                  child: PlayerSettingsTabsGlitch(
                    expanded: expanded,
                    child: const Text('upstream settings'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('upstream settings'), findsOneWidget);
      expect(find.text('업스케일'), findsNothing);
      await tester.tap(find.text('글리치'));
      await tester.pumpAndSettle();
      expect(find.text('upstream settings'), findsNothing);
      expect(find.text('업스케일'), findsOneWidget);
      expect(find.text('기본 업스케일'), findsNothing);
      expect(find.text('확장 기본 업스케일'), findsNothing);
      expect(find.text('프레임 보간'), findsOneWidget);
      expect(find.text('오버레이 통계'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(find.byType(Tab).first);
      await tester.pumpAndSettle();
      expect(find.text('upstream settings'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('on a TV the tab row is one focus stop and left/right switch', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(360, 480));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final node = FocusNode();
    addTearDown(node.dispose);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('ko'),
          home: Scaffold(
            body: SizedBox(
              width: 340,
              height: 400,
              child: PlayerSettingsTabsGlitch(
                expanded: true,
                tabsFocusNode: node,
                child: const Text('upstream settings'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    node.requestFocus();
    await tester.pumpAndSettle();
    expect(node.hasPrimaryFocus, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(find.text('업스케일'), findsOneWidget);
    expect(node.hasPrimaryFocus, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    expect(find.text('upstream settings'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(find.text('업스케일'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
