import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/glitch/modules/manga/reader/unfolded_margin_glitch.dart';
import 'package:mangayomi/glitch/modules/more/settings/settings_screen_glitch.dart';
import 'package:mangayomi/glitch/utils/duo_glitch.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shiori/shiori.dart';

class _Paths extends PathProviderPlatform {
  _Paths(this.path);
  final String path;
  @override
  Future<String> getApplicationSupportPath() async => path;
}

void main() {
  late ProviderContainer container;
  setUp(() async {
    final dir = await Directory.systemTemp.createTemp('unfolded-margin-');
    final previous = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _Paths(dir.path);
    container = ProviderContainer();
    addTearDown(() async {
      container.dispose();
      DuoGlitch.current = false;
      PathProviderPlatform.instance = previous;
      await dir.delete(recursive: true);
    });
    expect(await container.read(unfoldedMarginProviderGlitch.future), 0);
  });

  testWidgets('reader slider saves whole percentages on this device', (
    tester,
  ) async {
    final tile = GlitchSectionGlitch.of('reader')!
        .children()
        .whereType<UnfoldedMarginTileGlitch>()
        .single;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(home: Scaffold(body: tile)),
      ),
    );
    ShioriSliderRow row() => tester.widget(find.byType(ShioriSliderRow));
    expect((row().min, row().max, row().divisions), (0, 50, 50));
    expect(row().subtitle, isNull);
    expect(find.text('0%'), findsOneWidget);
    row().onChanged!(25);
    await tester.pump();
    expect(find.text('25%'), findsOneWidget);
    await tester.runAsync(() async {
      final saved = Completer<void>();
      final sub = container.listen(unfoldedMarginProviderGlitch, (_, next) {
        if (next.value == 25) saved.complete();
      });
      row().onChangeEnd!(25);
      await saved.future.timeout(const Duration(seconds: 5));
      sub.close();
    });
    await tester.pump();
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() async {
      container.invalidate(unfoldedMarginProviderGlitch);
      expect(await container.read(unfoldedMarginProviderGlitch.future), 25);
      final notifier = container.read(unfoldedMarginProviderGlitch.notifier);
      expect(() => notifier.set(-1), throwsRangeError);
      expect(() => notifier.set(51), throwsRangeError);
      await notifier.set(0);
      container.invalidate(unfoldedMarginProviderGlitch);
      expect(await container.read(unfoldedMarginProviderGlitch.future), 0);
    });
  });

  testWidgets('available width determines both margins and placeholder width', (
    tester,
  ) async {
    const image = SizedBox(key: ValueKey('image'));
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox(width: 600, child: unfoldedPageGlitch(25, image)),
        ),
      ),
    );
    final page = find.byWidget(image);
    expect(tester.getRect(page).left, 175);
    expect(tester.getSize(page).width, 450);
    expect(UnfoldedPageGlitch.widthOf(tester.element(page)), 450);
  });

  testWidgets(
    'only a flat fold, flat hinge or unfolded Duo enables vertical margins',
    (tester) async {
      await tester.runAsync(
        () => container.read(unfoldedMarginProviderGlitch.notifier).set(50),
      );
      Future<void> check(
        bool unfolded, {
        Size size = const Size(900, 700),
        ui.DisplayFeatureType? type,
        ui.DisplayFeatureState state = ui.DisplayFeatureState.postureFlat,
      }) async {
        const vertical = {
          ReaderMode.webtoon,
          ReaderMode.verticalContinuous,
          ReaderMode.vertical,
        };
        final values = <ReaderMode, int>{};
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MediaQuery(
              data: MediaQueryData(
                size: size,
                displayFeatures: [
                  if (type != null)
                    ui.DisplayFeature(
                      bounds: const Rect.fromLTWH(450, 0, 0, 700),
                      type: type,
                      state: state,
                    ),
                ],
              ),
              child: Consumer(
                builder: (context, ref, _) {
                  for (final mode in ReaderMode.values) {
                    values[mode] = unfoldedMarginGlitch(context, ref, mode);
                  }
                  return const SizedBox();
                },
              ),
            ),
          ),
        );
        for (final mode in ReaderMode.values) {
          expect(
            values[mode],
            unfolded && vertical.contains(mode) ? 50 : 0,
            reason: mode.name,
          );
        }
      }

      await check(false);
      await check(false, size: const Size(390, 800));
      await check(
        false,
        type: ui.DisplayFeatureType.cutout,
        state: ui.DisplayFeatureState.unknown,
      );
      await check(
        false,
        type: ui.DisplayFeatureType.fold,
        state: ui.DisplayFeatureState.postureHalfOpened,
      );
      await check(
        false,
        type: ui.DisplayFeatureType.hinge,
        state: ui.DisplayFeatureState.unknown,
      );
      await check(true, type: ui.DisplayFeatureType.fold);
      await check(true, type: ui.DisplayFeatureType.hinge);
      DuoGlitch.current = true;
      await check(false, size: const Size(599, 800));
      await check(true, size: const Size(600, 800));
      await check(true);
    },
  );
}
