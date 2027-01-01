import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/modules/widgets/tab_focus_glitch.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  tearDown(() => debugIsTvOverride = null);

  testWidgets('focused tab selects its page on TV only', (tester) async {
    late TabController controller;
    await tester.pumpWidget(
      MaterialApp(
        home: DefaultTabController(
          length: 3,
          child: Builder(
            builder: (context) {
              controller = DefaultTabController.of(context);
              return const SizedBox();
            },
          ),
        ),
      ),
    );
    debugIsTvOverride = false;
    expect(tabFocusSelectsGlitch(controller), isNull);
    debugIsTvOverride = true;
    final onFocus = tabFocusSelectsGlitch(controller)!;
    onFocus(false, 2);
    expect(controller.index, 0);
    onFocus(true, 2);
    await tester.pumpAndSettle();
    expect(controller.index, 2);
  });
}
