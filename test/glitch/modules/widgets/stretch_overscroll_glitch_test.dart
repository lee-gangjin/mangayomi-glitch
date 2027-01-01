import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/modules/widgets/stretch_overscroll_glitch.dart';

void main() {
  testWidgets('pulling past the top stretches with a plain transform', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        scrollBehavior: const GlitchScrollBehavior(),
        theme: ThemeData(platform: TargetPlatform.android),
        home: ListView(
          children: [
            for (var i = 0; i < 40; i++)
              SizedBox(height: 50, child: Text('$i')),
          ],
        ),
      ),
    );
    final indicator = find.byType(GlitchStretchOverscrollIndicator);
    expect(indicator, findsOneWidget);
    expect(find.byType(ImageFiltered), findsNothing);

    final gesture = await tester.startGesture(const Offset(200, 300));
    await gesture.moveBy(const Offset(0, 200));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    final transform = tester.widget<Transform>(
      find.descendant(of: indicator, matching: find.byType(Transform)).first,
    );
    expect(transform.transform.getRow(1).y, greaterThan(1.0));
    expect(transform.alignment, Alignment.topCenter);
    expect(find.byType(ImageFiltered), findsNothing);

    await gesture.up();
    await tester.pumpAndSettle();
    final settled = tester.widget<Transform>(
      find.descendant(of: indicator, matching: find.byType(Transform)).first,
    );
    expect(settled.transform.getRow(1).y, 1.0);
  });
}
