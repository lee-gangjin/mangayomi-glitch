import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/modules/widgets/hangul_keyboard_glitch.dart';

void main() {
  Future<TextEditingController> pump(
    WidgetTester tester, {
    bool enabled = true,
  }) async {
    final controller = TextEditingController();
    final changes = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: HangulKeyboardGlitch(
            controller: controller,
            enabled: enabled,
            onChanged: changes.add,
            child: TextField(controller: controller, autofocus: true),
          ),
        ),
      ),
    );
    await tester.pump();
    return controller;
  }

  Future<void> key(
    WidgetTester tester,
    LogicalKeyboardKey key, {
    String? character,
  }) async {
    await tester.sendKeyDownEvent(key, character: character);
    await tester.sendKeyUpEvent(key);
    await tester.pump();
  }

  setUp(() => HangulKeyboardGlitch.mode.value = false);

  testWidgets('물리 키보드 영문 키가 한글로 조합된다', (tester) async {
    final controller = await pump(tester);
    await key(tester, LogicalKeyboardKey.altRight);
    expect(HangulKeyboardGlitch.mode.value, isTrue);
    await key(tester, LogicalKeyboardKey.keyR, character: 'r');
    expect(controller.text, 'ㄱ');
    await key(tester, LogicalKeyboardKey.keyK, character: 'k');
    expect(controller.text, '가');
    await key(tester, LogicalKeyboardKey.keyT, character: 't');
    expect(controller.text, '갓');
    await key(tester, LogicalKeyboardKey.keyK, character: 'k');
    expect(controller.text, '가사');
    await key(tester, LogicalKeyboardKey.backspace);
    expect(controller.text, '가ㅅ');
    expect(controller.selection.baseOffset, 2);
    expect(find.text('한'), findsOneWidget);
  });

  testWidgets('영문 모드와 비활성 상태는 그대로 통과한다', (tester) async {
    final controller = await pump(tester);
    await key(tester, LogicalKeyboardKey.keyR, character: 'r');
    expect(controller.text, isEmpty);
    expect(find.text('A'), findsOneWidget);
    await tester.tap(find.text('A'));
    await tester.pump();
    expect(HangulKeyboardGlitch.mode.value, isTrue);
    expect(find.text('한'), findsOneWidget);
    final off = await pump(tester, enabled: false);
    expect(find.byType(ActionChip), findsNothing);
    await key(tester, LogicalKeyboardKey.keyR, character: 'r');
    expect(off.text, isEmpty);
  });
}
