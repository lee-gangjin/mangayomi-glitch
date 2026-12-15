import 'package:material_ui/material_ui.dart';
import 'package:mangayomi/glitch/utils/duo_glitch.dart';
import 'package:mangayomi/glitch/utils/duo_reserved_regions_glitch.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/glitch/modules/novel/widgets/novel_reader_surface_glitch.dart';
import 'package:mangayomi/glitch/modules/reader_common/widgets/reader_app_bar_glitch.dart';
import 'package:mangayomi/providers/reader_state_provider.dart';

class _ReaderTheme extends NovelReaderThemeState {
  @override
  String build() => '#292832';

  @override
  void set(String value) => state = value;
}

class _ReaderPadding extends NovelReaderPaddingState {
  @override
  int build() => 16;
}

void main() {
  tearDown(() {
    DuoGlitch.current = false;
    DuoReservedRegionsGlitch.regions.value = const [];
  });

  for (final device in [(false, 400.0), (true, 400.0), (true, 800.0)]) {
    testWidgets('novel body keeps bars independent for device=$device', (
      tester,
    ) async {
      DuoGlitch.current = device.$1;
      final size = Size(device.$2, 800);
      final folded = duoFoldedGlitch(size);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      const bodyKey = ValueKey('body');
      const barKey = ValueKey('bar');
      const numberKey = ValueKey('number');
      final visible = ValueNotifier(false);
      addTearDown(visible.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            novelReaderThemeStateProvider.overrideWith(_ReaderTheme.new),
            novelReaderPaddingStateProvider.overrideWith(_ReaderPadding.new),
          ],
          child: MaterialApp(
            home: MediaQuery(
              data: MediaQueryData(
                size: size,
                padding: const EdgeInsets.only(top: 24, bottom: 20),
                viewPadding: const EdgeInsets.only(top: 24, bottom: 20),
              ),
              child: NovelReaderSurfaceGlitch(
                child: SafeArea(
                  top: !device.$1,
                  right: !device.$1,
                  bottom: !folded,
                  child: ValueListenableBuilder<bool>(
                    valueListenable: visible,
                    builder: (context, shown, _) => Stack(
                      children: [
                        NovelReaderBodyGlitch(
                          isUiVisible: shown,
                          progress: const Padding(
                            padding: EdgeInsets.all(4),
                            child: SizedBox(
                              key: numberKey,
                              width: 50,
                              height: 16,
                            ),
                          ),
                          child: const SizedBox.expand(key: bodyKey),
                        ),
                        const Positioned(
                          top: 0,
                          left: 0,
                          right: 0,
                          child: SizedBox(key: barKey, height: 48),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      final body = find.byKey(bodyKey);
      final element = tester.element(body);
      final origin = device.$1 ? 0.0 : 24.0;
      for (final bottom in [80.0, 100.0]) {
        DuoReservedRegionsGlitch.regions.value = [
          Rect.fromLTRB(size.width - 60, 12, size.width - 10, bottom),
          Rect.fromLTRB(size.width - 60, 110, size.width - 10, 180),
          Rect.fromLTRB(size.width - 60, 650, size.width - 10, 780),
          const Rect.fromLTRB(0, 0, 40, 200),
        ];
        await tester.pump();
        final top = folded ? bottom - 16 : origin;
        final height = 800 - top - 24 - (folded ? 4 : 20);
        expect(tester.getTopLeft(body), Offset(0, top));
        expect(tester.getSize(body), Size(size.width, height));
        expect(tester.getTopLeft(find.byKey(barKey)).dy, origin);
        expect(
          tester.getBottomLeft(find.byKey(numberKey)).dy,
          folded ? 792 : 776,
        );
        visible.value = true;
        await tester.pump();
        expect(tester.getTopLeft(body).dy, top);
        expect(tester.getSize(body).height, height);
        expect(tester.element(body), same(element));
        final numberVisibility = find.ancestor(
          of: find.byKey(numberKey),
          matching: find.byType(Visibility),
        );
        if (device.$1) {
          expect(tester.widget<Visibility>(numberVisibility).visible, !folded);
        }
        visible.value = false;
        await tester.pump();
      }
      DuoReservedRegionsGlitch.regions.value = const [];
      await tester.pump();
      expect(tester.getTopLeft(body).dy, folded ? 8 : origin);
      expect(tester.getSize(find.byType(Material)), size);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('body keeps the immersive insets while the menu shows the bars', (
    tester,
  ) async {
    const bodyKey = ValueKey('body');
    const barKey = ValueKey('bar');
    final padding = ValueNotifier(EdgeInsets.zero);
    final size = ValueNotifier(const Size(400, 500));
    addTearDown(padding.dispose);
    addTearDown(size.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: ListenableBuilder(
          listenable: Listenable.merge([padding, size]),
          builder: (context, _) => MediaQuery(
            data: MediaQueryData(size: size.value, padding: padding.value),
            child: Align(
              alignment: Alignment.topLeft,
              child: SizedBox.fromSize(
                size: size.value,
                child: NovelReaderSafeAreaGlitch(
                  child: NovelReaderInsetGlitch(
                    child: Stack(
                      children: [
                        const SizedBox.expand(key: bodyKey),
                        Positioned(
                          top: 0,
                          left: 0,
                          right: 0,
                          child: ReaderBarPaddingGlitch(
                            isVisible: true,
                            fullScreen: true,
                            child: const SizedBox(key: barKey, height: 48),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    final body = find.byKey(bodyKey);
    expect(tester.getTopLeft(body).dy, 0);
    expect(tester.getSize(body).height, 500);
    expect(tester.getTopLeft(find.byKey(barKey)).dy, 0);
    padding.value = const EdgeInsets.only(top: 24, bottom: 48);
    await tester.pump();
    expect(tester.getTopLeft(body).dy, 0);
    expect(tester.getSize(body).height, 500);
    expect(tester.getTopLeft(find.byKey(barKey)).dy, 24);
    padding.value = EdgeInsets.zero;
    await tester.pump();
    expect(tester.getSize(body).height, 500);
    padding.value = const EdgeInsets.only(top: 59, bottom: 34);
    size.value = const Size(500, 400);
    await tester.pump();
    expect(tester.getTopLeft(body).dy, 59);
    expect(tester.getSize(body).height, 400 - 59 - 34);
    expect(tester.getTopLeft(find.byKey(barKey)).dy, 59);
    padding.value = const EdgeInsets.only(top: 59, bottom: 34);
    await tester.pump();
    expect(tester.getTopLeft(body).dy, 59);
    expect(tester.takeException(), isNull);
  });

  testWidgets('window insets and footer reduce page constraints exactly once', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    for (final size in [const Size(768, 1024), const Size(1024, 768)]) {
      tester.view.physicalSize = size;
      for (final insets in [
        const EdgeInsets.fromLTRB(12, 24, 12, 20),
        EdgeInsets.zero,
      ]) {
        for (final footer in [0.0, 24.0]) {
          late BoxConstraints measured;
          late EdgeInsets remainingInsets;
          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                novelReaderThemeStateProvider.overrideWith(_ReaderTheme.new),
              ],
              child: MaterialApp(
                home: MediaQuery(
                  data: MediaQueryData(
                    size: size,
                    padding: insets,
                    viewPadding: insets,
                  ),
                  child: NovelReaderSurfaceGlitch(
                    child: SafeArea(
                      child: Column(
                        children: [
                          Expanded(
                            child: SafeArea(
                              child: LayoutBuilder(
                                builder: (context, constraints) {
                                  measured = constraints;
                                  remainingInsets = MediaQuery.paddingOf(
                                    context,
                                  );
                                  return const SizedBox.expand();
                                },
                              ),
                            ),
                          ),
                          SizedBox(height: footer),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
          expect(measured.maxHeight, size.height - insets.vertical - footer);
          expect(measured.maxWidth, size.width - insets.horizontal);
          expect(remainingInsets, EdgeInsets.zero);
          expect(tester.getSize(find.byType(Material)), size);
          expect(
            tester.widget<Material>(find.byType(Material)).color,
            const Color(0xFF292832),
          );
          expect(tester.takeException(), isNull);
        }
      }
    }
  });

  testWidgets('reader theme covers the entire surface and updates live', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          novelReaderThemeStateProvider.overrideWith(_ReaderTheme.new),
        ],
        child: MaterialApp(
          home: NovelReaderSurfaceGlitch(
            child: SafeArea(child: SizedBox.expand()),
          ),
        ),
      ),
    );
    final container = ProviderScope.containerOf(
      tester.element(find.byType(NovelReaderSurfaceGlitch)),
    );
    container.read(novelReaderThemeStateProvider.notifier).set('#fafafa');
    await tester.pump();
    expect(
      tester.widget<Material>(find.byType(Material)).color,
      const Color(0xFFFAFAFA),
    );
    container.read(novelReaderThemeStateProvider.notifier).set('invalid');
    await tester.pump();
    expect(
      tester.widget<Material>(find.byType(Material)).color,
      const Color(0xFF292832),
    );
  });
}
