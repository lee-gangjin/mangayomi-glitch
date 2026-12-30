import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/l10n/l10n_delegates.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/modules/anime/widgets/subtitle_section_widget.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:mangayomi/glitch/modules/anime/subtitle_translation_player_glitch.dart';
import 'package:mangayomi/glitch/modules/anime/widgets/subtitle_translation_tiles_glitch.dart';
import 'package:mangayomi/glitch/services/translate/subtitle_document_glitch.dart';

class _Player extends Fake implements Player {
  @override
  final state = const PlayerState();
}

void main() {
  testWidgets(
    'failure keeps its mode and retry is only offered while enabled',
    (tester) async {
      final player = _Player();
      final controller = subtitleTranslationPlayerGlitch(player);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SubtitleTranslationTilesGlitch(
              player: player,
              mediaIdentity: 'fixture',
            ),
          ),
        ),
      );
      for (final mode in SubtitleTranslationModeGlitch.values) {
        controller.mode = mode;
        controller.error = const FormatException('subtitle_time');
        controller.refresh();
        await tester.pump();
        expect(find.text('Subtitle translation failed'), findsOneWidget);
        expect(
          find.text('Retry'),
          mode == SubtitleTranslationModeGlitch.off
              ? findsNothing
              : findsOneWidget,
        );
        expect(
          find.text(switch (mode) {
            SubtitleTranslationModeGlitch.off => 'Off',
            SubtitleTranslationModeGlitch.translated => 'Translation only',
            SubtitleTranslationModeGlitch.bilingual =>
              'Original and translation',
          }),
          findsOneWidget,
        );
      }
      controller.loading = true;
      controller.refresh();
      await tester.pump();
      expect(find.text('Loading'), findsOneWidget);
      expect(find.text('Subtitle translation failed'), findsNothing);
    },
  );
  testWidgets('translation follows all subtitle controls, tracks and actions', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 480);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final player = _Player();
    final delay = TextEditingController(text: '0');
    final speed = TextEditingController(text: '1.00');
    addTearDown(delay.dispose);
    addTearDown(speed.dispose);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('en'),
        home: Scaffold(
          body: SingleChildScrollView(
            child: SubtitleSectionWidget(
              player: player,
              videos: const [],
              isLocal: true,
              episode: Chapter(mangaId: 23, id: 17, name: 'Sample'),
              effectiveSubtitleTrack: null,
              isTrackSelected: (_, _) => false,
              onSetSubtitleTrack: (_) async {},
              subDelayController: delay,
              subSpeedController: speed,
              onDone: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final tiles = find.byType(SubtitleTranslationTilesGlitch);
    final component = tester.widget<SubtitleTranslationTilesGlitch>(tiles);
    expect(component.player, same(player));
    expect(component.mediaIdentity, '23:17');
    final l10n = AppLocalizations.of(tester.element(tiles))!;
    double y = 0;
    for (final title in [
      l10n.load_own_subtitles,
      l10n.search_subtitles,
      'AI subtitle translation',
      'Translation provider',
      'Source language',
      'Target language',
    ]) {
      final row = find.text(title);
      expect(row, findsOneWidget);
      final top = tester.getTopLeft(row).dy;
      expect(top, greaterThan(y));
      y = top;
    }
    final mode = find.text('AI subtitle translation');
    await tester.ensureVisible(mode);
    await tester.pumpAndSettle();
    await tester.tap(mode);
    await tester.pumpAndSettle();
    expect(find.text('Original and translation'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets('missing selection and non-text tracks have distinct status', (
    tester,
  ) async {
    final player = _Player();
    final controller = subtitleTranslationPlayerGlitch(player);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SubtitleTranslationTilesGlitch(
            player: player,
            mediaIdentity: 'fixture',
          ),
        ),
      ),
    );
    controller.error = const FormatException('subtitle_track_unselected');
    controller.refresh();
    await tester.pump();
    expect(find.text('No subtitle selected'), findsOneWidget);
    controller.error = const FormatException('subtitle_text_unavailable');
    controller.refresh();
    await tester.pump();
    expect(find.text('No text subtitles'), findsOneWidget);
  });
  testWidgets('translation starts off and offers both display modes', (
    tester,
  ) async {
    final player = _Player();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SubtitleTranslationTilesGlitch(
            player: player,
            mediaIdentity: 'episode',
          ),
        ),
      ),
    );
    expect(
      subtitleTranslationPlayerGlitch(player).mode,
      SubtitleTranslationModeGlitch.off,
    );
    expect(find.text('AI subtitle translation'), findsOneWidget);
    expect(find.text('Off'), findsOneWidget);
    await tester.tap(find.text('AI subtitle translation'));
    await tester.pumpAndSettle();
    expect(find.text('Translation only'), findsOneWidget);
    expect(find.text('Original and translation'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
