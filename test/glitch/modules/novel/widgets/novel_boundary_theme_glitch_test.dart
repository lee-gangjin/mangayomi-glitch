import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shiori/shiori.dart';
import 'package:mangayomi/glitch/modules/novel/novel_chapter_boundary_glitch.dart';
import 'package:mangayomi/glitch/modules/novel/widgets/novel_reader_surface_glitch.dart';
import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/l10n/l10n_delegates.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/modules/manga/reader/widgets/chapter_transition_page.dart';
import 'package:mangayomi/modules/reader_common/providers/chapter_display.dart';
import 'package:mangayomi/providers/reader_state_provider.dart';

class _Background extends NovelReaderThemeState {
  @override
  String build() => '#292832';
  @override
  void set(String value) => state = value;
}

class _Text extends NovelReaderTextColorState {
  @override
  String build() => '#ffffff';
}

class _ByTitle extends ChapterNumberDisplay {
  @override
  Set<int> build() => {};
}

void main() {
  {
    for (final previous in [false, true]) {
      testWidgets('boundary follows reader colors: previous=$previous', (
        tester,
      ) async {
        final proceeded = <bool>[];
        final a = Chapter(id: 1, mangaId: 1, name: 'A', archivePath: 'a');
        final b = Chapter(id: 2, mangaId: 1, name: 'B', archivePath: 'b');
        final c = Chapter(id: 3, mangaId: 1, name: 'C', archivePath: 'c');
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              novelReaderThemeStateProvider.overrideWith(_Background.new),
              novelReaderTextColorStateProvider.overrideWith(_Text.new),
              chapterNumberDisplayProvider.overrideWith(_ByTitle.new),
            ],
            child: MaterialApp(
              theme: ThemeData.light(),
              localizationsDelegates: appLocalizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: NovelReaderSurfaceGlitch(
                child: Stack(
                  children: [
                    Positioned.fill(
                      child: NovelChapterBoundaryPageGlitch(
                        leading: previous,
                        chapter: b,
                        previous: a,
                        next: c,
                        mangaName: 'Novel',
                        readerMode: ReaderMode.ltr,
                        onProceed: proceeded.add,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        final container = ProviderScope.containerOf(
          tester.element(find.byType(NovelReaderSurfaceGlitch)),
        );
        for (final value in [
          ('#292832', const Color(0xff292832)),
          ('#ffffff', Colors.white),
          ('#f4ecd8', const Color(0xfff4ecd8)),
        ]) {
          container.read(novelReaderThemeStateProvider.notifier).set(value.$1);
          await tester.pump();
          final context = tester.element(find.byType(ChapterTransitionPage));
          final colors = context.shiori.color;
          expect(colors.ink0, value.$2);
          expect(
            tester.widget<Material>(find.byType(Material).first).color,
            value.$2,
          );
          for (final fg in [colors.fg, colors.accentInk]) {
            final a = fg.computeLuminance(), b = value.$2.computeLuminance();
            expect(
              (a > b ? a + .05 : b + .05) / (a > b ? b + .05 : a + .05),
              greaterThanOrEqualTo(4.5),
            );
          }
          expect(tester.takeException(), isNull);
        }
        await tester.tap(find.byType(ShioriButton));
        await tester.pump();
        expect(proceeded, [!previous]);
        expect(tester.takeException(), isNull);
      });
    }
  }
}
