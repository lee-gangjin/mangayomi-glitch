import 'package:flutter/rendering.dart';
import 'package:mangayomi/modules/library/providers/library_filter_provider.dart';

import 'dart:io';

import 'package:isar_community/isar.dart';
import 'package:mangayomi/main.dart' as app;
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/history.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flex_color_scheme/flex_color_scheme.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/l10n/l10n_delegates.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/modules/library/tv_home/widgets/tv_home_hero.dart';
import 'package:shiori/shiori.dart';

void main() {
  late Directory directory;
  late Isar database;
  setUp(() async {
    await Isar.initializeIsarCore(download: true);
    directory = await Directory.systemTemp.createTemp('tv-hero-test');
    database = await Isar.open([
      MangaSchema,
      ChapterSchema,
      HistorySchema,
    ], directory: directory.path);
    app.isar = database;
  });
  tearDown(() async {
    await database.close(deleteFromDisk: true);
    await directory.delete(recursive: true);
  });
  testWidgets('TV dwell and painting remain bounded with animations disabled', (
    tester,
  ) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    var paints = 0;
    await tester.pumpWidget(
      _host(
        _PaintCounter(
          onPaint: () => paints++,
          child: TvHomeHero(items: _items()),
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('First'), findsOneWidget);
    expect(find.text('Second'), findsNothing);
    paints = 0;
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(
      paints,
      0,
      reason: 'Progress ticks must not repaint the blurred hero',
    );
    await tester.pump(const Duration(milliseconds: 5500));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Second'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('empty hero stops its rotation clock', (tester) async {
    await tester.pumpWidget(_host(TvHomeHero(items: _items())));
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpWidget(_host(const TvHomeHero(items: [])));
    await tester.pump(const Duration(seconds: 8));
    expect(tester.takeException(), isNull);
    expect(tester.binding.transientCallbackCount, 0);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('rebuilding a focused hero keeps rotation paused', (
    tester,
  ) async {
    await tester.pumpWidget(_host(TvHomeHero(items: _items())));
    await tester.pump();
    Focus.of(tester.element(find.text('Continue'))).requestFocus();
    await tester.pump();
    await tester.pumpWidget(_host(TvHomeHero(items: _items())));
    await tester.pump(const Duration(seconds: 8));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('First'), findsOneWidget);
    expect(find.text('Second'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}

List<Manga> _items() => [
  for (var i = 1; i <= 2; i++)
    Manga(
      id: i,
      source: null,
      author: null,
      artist: null,
      genre: null,
      imageUrl: null,
      lang: null,
      link: null,
      name: i == 1 ? 'First' : 'Second',
      status: Status.ongoing,
      description: null,
      sourceId: null,
    ),
];

Widget _host(Widget child) => ProviderScope(
  overrides: [
    libraryCountsGlitchProvider.overrideWith(
      (ref) => Stream.value(const LibraryCountsGlitch({}, 0)),
    ),
  ],
  child: MaterialApp(
    theme: buildShioriTheme(
      brightness: Brightness.dark,
      colors: FlexColor.schemesList[2].dark,
      tintSurfaces: false,
      blendLevel: 10,
      density: ShioriDensity.phone,
    ),
    locale: const Locale('en'),
    localizationsDelegates: appLocalizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(body: child),
  ),
);

class _PaintCounter extends SingleChildRenderObjectWidget {
  const _PaintCounter({required this.onPaint, required super.child});
  final VoidCallback onPaint;
  @override
  RenderObject createRenderObject(BuildContext context) =>
      _PaintCounterBox(onPaint);
}

class _PaintCounterBox extends RenderProxyBox {
  _PaintCounterBox(this.onPaint);
  final VoidCallback onPaint;
  @override
  void paint(PaintingContext context, Offset offset) {
    onPaint();
    super.paint(context, offset);
  }
}
