import 'package:shiori/shiori.dart';
import 'package:mangayomi/l10n/l10n_delegates.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/glitch/modules/anime/video_enhance_tiles_glitch.dart';
import 'package:mangayomi/modules/anime/widgets/unified_settings_sheet.dart';
import 'package:mangayomi/modules/anime/widgets/tv_player_settings_panel.dart';
import 'package:media_kit/media_kit.dart' show Player;

class _Player extends Fake implements Player {}

void main() {
  for (final tv in [false, true]) {
    testWidgets(
      'video processing is in the player list on small screens, TV=$tv',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(360, 480));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final node = FocusNode();
        final speed = ValueNotifier(1.0);
        addTearDown(node.dispose);
        addTearDown(speed.dispose);
        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              localizationsDelegates: appLocalizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              locale: const Locale('ko'),
              home: Scaffold(
                body: Builder(
                  builder: (context) => tv
                      ? TvPlayerSettingsPanel(
                          player: _Player(),
                          speedListenable: speed,
                          onSetSpeed: (_) {},
                          qualityOptions: () => [],
                          subtitleOptions: () => [],
                          audioOptions: () => [],
                          headerFocusNode: node,
                          onExitLeft: () {},
                          onClose: () {},
                        )
                      : UnifiedSettingsSheet(
                          title: 'Player',
                          entries: [
                            SettingsEntry(
                              label: videoProcessingTitleGlitch(context),
                              icon: Symbols.auto_awesome_rounded,
                              contentBuilder: (_) =>
                                  const VideoEnhanceSectionGlitch(),
                            ),
                          ],
                        ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(Tab), findsNothing);
        expect(find.text('Shaders'), findsNothing);
        expect(find.text('글리치'), findsNothing);
        await tester.ensureVisible(find.text('영상 처리'));
        await tester.tap(find.text('영상 처리'));
        await tester.pumpAndSettle();
        expect(find.text('업스케일'), findsOneWidget);
        expect(find.text('기본 업스케일'), findsNothing);
        expect(find.text('확장 기본 업스케일'), findsNothing);
        expect(find.text('프레임 보간'), findsOneWidget);
        expect(find.text('오버레이 통계'), findsOneWidget);
        if (tv) {
          node.requestFocus();
          await tester.pump();
          await tester.sendKeyEvent(LogicalKeyboardKey.enter);
          await tester.pumpAndSettle();
          expect(find.text('업스케일'), findsNothing);
        }
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }
}
