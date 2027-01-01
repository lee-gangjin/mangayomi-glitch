import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/modules/widgets/text_field_focus_glitch.dart';
import 'package:mangayomi/l10n/l10n_delegates.dart';
import 'package:mangayomi/modules/library/widgets/search_text_form_field.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Future<void> pumpField(WidgetTester tester, {int? maxLines = 1}) async {
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) =>
            TvTextKeysGlitch(enabled: true, child: child!),
        home: Scaffold(
          body: Column(
            children: [
              TextField(autofocus: true, maxLines: maxLines),
              ElevatedButton(onPressed: () {}, child: const Text('next')),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
  }

  bool onField() =>
      primaryFocus?.context?.findAncestorStateOfType<EditableTextState>() !=
      null;

  testWidgets('down leaves a single-line field', (tester) async {
    await pumpField(tester);
    expect(onField(), isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    expect(onField(), isFalse);
  });

  testWidgets('down stays in a multi-line field', (tester) async {
    await pumpField(tester, maxLines: null);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    expect(onField(), isTrue);
  });

  testWidgets('multi-line Up and Down move the caret', (tester) async {
    await pumpField(tester, maxLines: 3);
    await tester.enterText(find.byType(TextField), 'first\nsecond');
    final field = tester.state<EditableTextState>(find.byType(EditableText));
    field.widget.controller.selection = const TextSelection.collapsed(
      offset: 0,
    );
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    expect(field.widget.controller.selection.baseOffset, greaterThan(0));
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pump();
    expect(field.widget.controller.selection.baseOffset, 0);
  });

  testWidgets('OK brings back a keyboard that was dismissed', (tester) async {
    await pumpField(tester);
    tester.testTextInput.hide();
    expect(tester.testTextInput.isVisible, isFalse);
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pump();
    expect(tester.testTextInput.isVisible, isTrue);
    expect(onField(), isTrue);
  });

  testWidgets('a search field opened by key takes the focus', (tester) async {
    var searching = false;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: appLocalizationsDelegates,
        home: StatefulBuilder(
          builder: (context, setState) => Scaffold(
            body: Column(
              children: [
                Row(
                  children: [
                    if (searching)
                      SeachFormTextField(
                        onChanged: (_) {},
                        onPressed: () {},
                        onSuffixPressed: () {},
                        controller: TextEditingController(),
                      )
                    else
                      IconButton(
                        onPressed: () => setState(() => searching = true),
                        icon: const Icon(Icons.search),
                      ),
                  ],
                ),
                ElevatedButton(
                  autofocus: true,
                  onPressed: () {},
                  child: const Text('library'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.byType(SeachFormTextField), findsOneWidget);
    expect(onField(), isTrue);
    expect(tester.testTextInput.isVisible, isTrue);
  });
}
