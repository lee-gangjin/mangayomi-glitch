import 'package:flutter_html/flutter_html.dart';

import 'package:go_router/go_router.dart';
import 'package:mangayomi/glitch/modules/novel/novel_route_glitch.dart';

import 'package:mangayomi/modules/novel/widgets/novel_bottom_bar.dart';
import 'package:mangayomi/modules/novel/widgets/novel_html_content.dart';

import 'package:mangayomi/services/get_html_content.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'novel_reader_harness_glitch.dart';
import '../../repositories/settle_database_glitch.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/l10n/l10n_delegates.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/modules/novel/novel_reader_view.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  novelReaderHarnessGlitch();
  testWidgets('vertical exact coordinates across chapter sizes and neighbors', (
    tester,
  ) async {
    for (final chapterIndex in [1, 5, -1]) {
      for (final count in chapterIndex == 1 ? [8, 180] : [20]) {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final id = chapters[chapterIndex < 0 ? 0 : chapterIndex].id!;
        db.writeTxnSync(() {
          final settings = db.settings.where().findFirstSync()!;
          settings.personalReaderModeList!.first.readerMode =
              ReaderMode.verticalContinuous;
          db.settings.putSync(settings);
          if (chapterIndex < 0) {
            db.chapters.deleteAllSync(
              chapters.skip(1).map((c) => c.id!).toList(),
            );
          }
          for (final c in chapterIndex < 0 ? chapters.take(1) : chapters) {
            db.chapters.putSync(
              db.chapters.getSync(c.id!)!
                ..lastPageRead = '0'
                ..isRead = false,
            );
          }
        });
        final router = GoRouter(
          routes: [
            GoRoute(
              path: '/',
              builder: (_, _) => const Scaffold(body: Text('List')),
            ),
            novelReaderRouteGlitch(
              (id) => NovelReaderView(key: ValueKey(id), chapterId: id),
            ),
          ],
        );
        addTearDown(router.dispose);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              getHtmlContentProvider.overrideWith(
                (ref, c) async => (
                  List.generate(
                    count,
                    (i) =>
                        '<p>Chapter${c.id} Paragraph$i has distinct text for the actual viewport anchor and progress.</p>',
                  ).join(),
                  null,
                ),
              ),
            ],
            child: MaterialApp.router(
              routerConfig: router,
              localizationsDelegates: appLocalizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
            ),
          ),
        );
        Future<void> settle() async {
          for (var i = 0; i < 40; i++) {
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 1)),
            );
            await tester.pump(const Duration(milliseconds: 16));
          }
        }

        dynamic state() => tester.state(find.byType(NovelWebView));
        Finder paragraph(int number) => find.byWidgetPredicate(
          (w) =>
              w is RichText &&
              w.text.toPlainText().startsWith('Chapter$id Paragraph$number '),
        );
        final slider = find.descendant(
          of: find.byType(NovelBottomBar),
          matching: find.byType(Slider),
        );
        Future<void> close() async {
          router.pop();
          await settle();
          await settleDatabaseGlitch(tester);
        }

        Future<void> open() async {
          router.pushNamed('novelReaderView', extra: id);
          // Chapter chunks are prepared on an isolate, outside the frame clock.
          for (var i = 0; i < 10; i++) {
            await settle();
            if (find.byType(Html).evaluate().isNotEmpty) return;
          }
          fail('Chapter $id did not render its $count paragraphs');
        }

        await open();
        final ScrollController scroll = state().scrollController;
        final viewport = find.byWidgetPredicate(
          (w) => w is Scrollable && w.controller == scroll,
        );
        final bodyStart = find
            .ancestor(of: paragraph(0).first, matching: find.byType(Html))
            .first;
        expect(
          tester.getTopLeft(bodyStart).dy,
          closeTo(tester.getTopLeft(viewport).dy, 0.001),
          reason: 'unread physical body starts at viewport origin',
        );
        expect(
          tester.getTopLeft(paragraph(0).first).dy,
          greaterThanOrEqualTo(tester.getTopLeft(viewport).dy),
          reason: 'first paragraph is fully visible including its font leading',
        );
        expect(state().offset, 0.0, reason: 'unread logical progress');
        expect(state().currentSpreadIndex, 0, reason: 'unread page index');
        expect(
          find.descendant(
            of: find.byType(NovelScrollProgressBanner),
            matching: find.text('0 %'),
          ),
          findsOneWidget,
        );
        expect(
          tester.widget<Slider>(slider).value,
          0.0,
          reason: 'unread displayed progress',
        );
        for (final progress in count == 8 ? [0.0] : [0.25, 0.0, 1.0]) {
          tester.widget<Slider>(slider).onChanged!(progress);
          await settle();
          final expected = state().offset as double;
          expect(expected, closeTo(count == 8 ? 0 : progress, 0.000001));
          final visible = find.byWidgetPredicate((w) {
            if (w is! RichText ||
                !w.text.toPlainText().startsWith('Chapter$id Paragraph')) {
              return false;
            }
            final rect = tester.getRect(find.byWidget(w));
            return rect.bottom > 50 && rect.top < 750;
          });
          final body = tester
              .widget<RichText>(visible.first)
              .text
              .toPlainText();
          final y = tester.getTopLeft(visible.first).dy;
          for (var round = 0; round < 2; round++) {
            await close();
            expect(
              double.parse(db.chapters.getSync(id)!.lastPageRead!),
              closeTo(expected, 0.000001),
              reason: 'durable progress round $round',
            );
            await open();
            expect(
              state().offset,
              closeTo(expected, 0.000001),
              reason: 'logical progress round $round',
            );
            expect(
              tester.widget<Slider>(slider).value,
              closeTo(expected, 0.000001),
              reason: 'display round $round',
            );
            expect(
              find.descendant(
                of: find.byType(NovelScrollProgressBanner),
                matching: find.text('${(expected * 100).toInt()} %'),
              ),
              findsOneWidget,
            );
            final anchor = find.byWidgetPredicate(
              (w) => w is RichText && w.text.toPlainText() == body,
            );
            expect(
              tester.getTopLeft(anchor.first).dy,
              closeTo(y, 0.001),
              reason: 'physical paragraph round $round',
            );
          }
        }
        await close();
        await tester.pumpWidget(const SizedBox());
        await settleDatabaseGlitch(tester);
      }
    }
  });
}
