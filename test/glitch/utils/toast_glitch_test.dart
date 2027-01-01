import 'package:bot_toast/bot_toast.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/router/router.dart';
import 'package:mangayomi/utils/toast_glitch.dart';
import 'package:shiori/shiori.dart';

void main() {
  testWidgets('leading widget replaces the app icon, save-failed is Korean', (
    tester,
  ) async {
    late BuildContext context;
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigatorKey,
        builder: BotToastInit(),
        navigatorObservers: [BotToastNavigatorObserver()],
        locale: const Locale('ko'),
        supportedLocales: const [Locale('ko'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: Builder(
          builder: (c) {
            context = c;
            return const Scaffold(body: SizedBox.expand());
          },
        ),
      ),
    );

    final dismiss = botToast(
      '이전 회차 준비 중',
      second: 60,
      leading: toastSpinnerGlitch(context),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.text('이전 회차 준비 중'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.byType(Image), findsNothing);
    dismiss();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('이전 회차 준비 중'), findsNothing);

    toastSaveFailedGlitch(context);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.text('설정을 저장하지 못했습니다.'), findsOneWidget);
    expect(find.byType(Image), findsOneWidget);
    BotToast.cleanAll();
    await tester.pump(const Duration(milliseconds: 250));
  });

  testWidgets('repeated progress toasts leave one toast on screen', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigatorKey,
        builder: BotToastInit(),
        home: const Scaffold(body: SizedBox.expand()),
      ),
    );

    botToast('0/3', second: 30);
    await tester.pump();
    for (var done = 1; done <= 3; done++) {
      botToast('$done/3', animationDuration: 0, onlyOne: false);
      await tester.pump();
      expect(find.byType(ShioriToastCard), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 1));
      expect(find.byType(ShioriToastCard), findsOneWidget);
      expect(find.text('$done/3'), findsOneWidget);
    }
    BotToast.cleanAll();
    await tester.pump(const Duration(milliseconds: 250));
  });
}
