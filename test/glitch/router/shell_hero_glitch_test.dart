import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/modules/widgets/cover_hero.dart';
import 'package:mangayomi/router/shell_hero_glitch.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets(
    'a cover returns to its tile after the detail page closes on another tab',
    (tester) async {
      final navigator = GlobalKey<NavigatorState>();
      final index = ValueNotifier(0);
      const tile = Key('tile');
      Widget cover(Key? key) => Hero(
        tag: 'cover',
        flightShuttleBuilder: coverFlightShuttleGlitch,
        child: SizedBox(key: key, width: 40, height: 60),
      );
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: navigator,
          home: ValueListenableBuilder(
            valueListenable: index,
            builder: (context, shown, _) => Stack(
              children: [
                for (final (i, child) in shellHeroChildrenGlitch([
                  Scaffold(body: Center(child: cover(tile))),
                  const Scaffold(body: Text('more')),
                ], shown).indexed)
                  Offstage(offstage: i != shown, child: child),
              ],
            ),
          ),
        ),
      );
      navigator.currentState!.push(
        MaterialPageRoute<void>(
          builder: (_) => Scaffold(body: Align(child: cover(null))),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(tile), findsNothing);

      index.value = 1;
      navigator.currentState!.pop();
      await tester.pumpAndSettle();
      index.value = 0;
      await tester.pumpAndSettle();
      expect(find.byKey(tile), findsOneWidget);
    },
  );
}
