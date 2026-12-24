import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'novel_reader_harness_glitch.dart';
import '../../repositories/settle_database_glitch.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/glitch/modules/novel/widgets/novel_tap_zones_glitch.dart';
import 'package:mangayomi/glitch/modules/reader_common/widgets/reader_app_bar_glitch.dart';
import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/l10n/l10n_delegates.dart';
import 'package:mangayomi/modules/novel/novel_reader_view.dart';
import 'package:mangayomi/modules/reader_common/widgets/reader_app_bar.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  novelReaderHarnessGlitch(count: 1);
  testWidgets('the paged novel menu shows the bars and keeps the pages', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    tester.view.padding = FakeViewPadding.zero;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPadding);
    final html = List.generate(
      80,
      (i) => '<p>Paragraph $i: enough text to fill a few pages.</p>',
    ).join();
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: NovelWebView(chapter: chapter, result: AsyncData((html, null))),
        ),
      ),
    );
    final dynamic state = tester.state(find.byType(NovelWebView));
    for (var i = 0; i < 200 && !state.scrolled; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(state.scrolled, true);
    final pagination = state.cachedPagination;
    final bar = find.descendant(
      of: find.byType(ReaderBarPaddingGlitch),
      matching: find.byType(SizedBox),
    );

    calls.clear();
    final rebuilt = <Type>{};
    debugOnRebuildDirtyWidget = (e, _) => rebuilt.add(e.widget.runtimeType);
    addTearDown(() => debugOnRebuildDirtyWidget = null);
    await tester.tapAt(tester.getCenter(find.byType(NovelTapZonesGlitch)));
    await tester.pump();
    debugOnRebuildDirtyWidget = null;
    expect(calls, ['SystemChrome.setEnabledSystemUIOverlays']);
    expect(rebuilt, contains(ReaderAppBar));
    expect(rebuilt, isNot(contains(NovelWebView)));
    tester.view.padding = const FakeViewPadding(top: 24, bottom: 48);
    await tester.pump(const Duration(seconds: 1));
    expect(tester.getTopLeft(bar.first).dy, 24);
    expect(state.cachedPagination, same(pagination));

    calls.clear();
    await tester.tapAt(tester.getCenter(find.byType(NovelTapZonesGlitch)));
    await tester.pump();
    expect(calls, ['SystemChrome.setEnabledSystemUIMode']);
    tester.view.padding = FakeViewPadding.zero;
    await tester.pump(const Duration(seconds: 1));
    expect(state.cachedPagination, same(pagination));
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox());
    await settleDatabaseGlitch(tester);
  });
}
