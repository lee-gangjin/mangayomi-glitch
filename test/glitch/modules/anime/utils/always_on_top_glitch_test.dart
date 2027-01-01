import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/modules/anime/utils/always_on_top_glitch.dart';

class PinPage extends StatefulWidget {
  const PinPage({super.key});
  @override
  State<PinPage> createState() => _PinPageState();
}

class _PinPageState extends State<PinPage> with AlwaysOnTopGlitch {
  @override
  bool get supportsAlwaysOnTop => true;
  @override
  Widget build(BuildContext context) => TextButton(
    onPressed: toggleAlwaysOnTop,
    child: Text(alwaysOnTop ? 'pinned' : 'unpinned'),
  );
}

void main() {
  testWidgets('pin survives episode replacement and can be switched off', (
    tester,
  ) async {
    var pinned = false;
    final writes = <bool>[];
    const channel = MethodChannel('window_manager');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
      call,
    ) async {
      if (call.method == 'isAlwaysOnTop') return pinned;
      if (call.method == 'setAlwaysOnTop') {
        pinned = (call.arguments as Map)['isAlwaysOnTop'] as bool;
        writes.add(pinned);
      }
      return null;
    });
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        channel,
        null,
      ),
    );
    await tester.pumpWidget(const MaterialApp(home: PinPage(key: ValueKey(1))));
    await tester.pumpAndSettle();
    await tester.tap(find.text('unpinned'));
    await tester.pumpAndSettle();
    await tester.pumpWidget(const MaterialApp(home: SizedBox()));
    await tester.pumpAndSettle();
    expect(pinned, isTrue);
    await tester.pumpWidget(const MaterialApp(home: PinPage(key: ValueKey(2))));
    await tester.pumpAndSettle();
    expect(find.text('pinned'), findsOneWidget);
    await tester.tap(find.text('pinned'));
    await tester.pumpAndSettle();
    expect(pinned, isFalse);
    expect(writes, [true, false]);
  });
}
