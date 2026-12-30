import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:mangayomi/glitch/modules/anime/subtitle_translation_player_glitch.dart';
import 'package:mangayomi/glitch/modules/anime/widgets/subtitle_translation_tiles_glitch.dart';
import 'package:mangayomi/glitch/services/translate/subtitle_document_glitch.dart';

class _Player extends Fake implements Player {}

void main() {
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
