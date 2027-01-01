import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/modules/main_view/duo_glass_glitch.dart';
import 'package:mangayomi/modules/main_view/duo_system_bar_glitch.dart';
import 'package:mangayomi/utils/duo_glitch.dart';
import 'package:go_router/go_router.dart';
import 'package:shiori/shiori.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late List<Map<String, Object?>?> updates;

  setUp(() {
    updates = [];
    DuoSystemBarGlitch.reset();
    messenger.setMockMethodCallHandler(DuoSystemBarGlitch.channel, (
      call,
    ) async {
      if (call.method == 'update') {
        updates.add((call.arguments as Map?)?.cast<String, Object?>());
      }
      return null;
    });
  });

  tearDown(() {
    messenger.setMockMethodCallHandler(DuoSystemBarGlitch.channel, null);
    DuoSystemBarGlitch.onTab = null;
    DuoSystemBarGlitch.onBack = null;
    DuoSystemBarGlitch.edge.value = 0;
  });

  test('the vertical bar follows the edge', () async {
    expect(DuoSystemBarGlitch.vertical, isFalse);
    await DuoSystemBarGlitch.handle(const MethodCall('edge', 2));
    expect(DuoSystemBarGlitch.vertical, isTrue);
    await DuoSystemBarGlitch.handle(const MethodCall('edge', 0));
    expect(DuoSystemBarGlitch.vertical, isFalse);
  });

  test(
    'sync sends the tab list once until it changes, and null hides',
    () async {
      final state = DuoSystemBarGlitch.state(
        items: const [DuoGlassTabGlitch(code: 0xE865, label: 'Library')],
        selected: 0,
      );
      DuoSystemBarGlitch.sync(state);
      DuoSystemBarGlitch.sync(state);
      await Future<void>.delayed(Duration.zero);
      expect(updates, hasLength(1));
      final sent = updates.single!;
      expect((sent['items'] as List).single, {
        'code': 0xE865,
        'label': 'Library',
      });
      expect(sent['selected'], 0);
      expect(sent['iconSize'], ShioriIconSize.large.value);
      expect(sent['back'], isFalse);
      DuoSystemBarGlitch.sync(null);
      await Future<void>.delayed(Duration.zero);
      expect(updates.last, isNull);
    },
  );

  test('native tab and back taps reach the Dart callbacks', () async {
    int? selected;
    var backs = 0;
    DuoSystemBarGlitch.onTab = (i) => selected = i;
    DuoSystemBarGlitch.onBack = () => backs++;
    await DuoSystemBarGlitch.handle(const MethodCall('tab', 2));
    await DuoSystemBarGlitch.handle(const MethodCall('back'));
    expect(selected, 2);
    expect(backs, 1);
    final state = DuoSystemBarGlitch.state(
      items: const [],
      selected: -1,
      back: true,
    );
    expect(state['back'], isTrue);
    expect(state['backCode'], duoBackCodeGlitch);
    expect(state['turns'], isEmpty);
  });

  testWidgets('the reader rail keeps back and page turns on the system bar', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(466, 678);
    tester.view.devicePixelRatio = 1;
    tester.view.padding = const FakeViewPadding(right: 84);
    addTearDown(tester.view.reset);
    final turned = <bool>[];
    final owner = Object();
    var menus = 0;
    DuoReaderTurnGlitch.attach(owner, turned.add, () => menus++);
    addTearDown(() => DuoReaderTurnGlitch.detach(owner));
    addTearDown(() => DuoSystemBarGlitch.onTurn = null);
    late final GoRouter router;
    router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => const SizedBox(),
          routes: [
            GoRoute(
              path: 'reader',
              builder: (context, _) => duoSystemBarTurnsGlitch(
                context,
                router,
                const SizedBox.expand(key: ValueKey('page')),
              ),
            ),
          ],
        ),
      ],
      initialLocation: '/reader',
    );
    addTearDown(router.dispose);
    DuoSystemBarGlitch.edge.value = 2;
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pumpAndSettle();
    expect(updates.last!['back'], isTrue);
    expect(updates.last!['items'], isEmpty);
    expect(updates.last!['turns'], ['Previous page', 'Next page', 'Menu']);
    expect(updates.last!['turnCodes'], duoTurnCodesGlitch);
    expect(tester.getSize(find.byKey(const ValueKey('page'))).width, 466 - 84);
    await DuoSystemBarGlitch.handle(const MethodCall('turn', 1));
    await DuoSystemBarGlitch.handle(const MethodCall('turn', 0));
    await DuoSystemBarGlitch.handle(const MethodCall('turn', 2));
    expect(turned, [true, false]);
    expect(menus, 1);
  });

  testWidgets('the reader shows the system back only with its chrome', (
    tester,
  ) async {
    readerChromeVisibleGlitch.value = false;
    addTearDown(() => readerChromeVisibleGlitch.value = false);
    late final GoRouter router;
    router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => const SizedBox(),
          routes: [
            GoRoute(
              path: 'reader',
              builder: (_, _) =>
                  duoSystemBarReaderGlitch(router, const Text('reader')),
            ),
          ],
        ),
      ],
      initialLocation: '/reader',
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pumpAndSettle();
    expect(find.text('reader'), findsOneWidget);
    expect(updates.last!['items'], isEmpty);
    expect(updates.last!['back'], isFalse);
    readerChromeVisibleGlitch.value = true;
    await tester.pump();
    expect(updates.last!['back'], isTrue);
    expect(updates.last!['items'], isEmpty);
  });
}
