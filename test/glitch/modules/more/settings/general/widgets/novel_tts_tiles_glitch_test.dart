import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';
import 'package:mangayomi/glitch/modules/more/settings/general/widgets/novel_tts_tiles_glitch.dart';
import 'package:mangayomi/glitch/services/novel_defaults_glitch.dart';
import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/l10n/l10n_delegates.dart';

class _Store extends NovelDefaultsStoreGlitch {
  _Store() : super(() async => Directory.systemTemp);
  NovelDefaultsConfigGlitch saved = NovelDefaultsConfigGlitch.defaults;
  @override
  Future<NovelDefaultsConfigGlitch> load() async => saved;
  @override
  Future<void> save(NovelDefaultsConfigGlitch config) async => saved = config;
}

void main() {
  tearDown(
    () => NovelDefaultsGlitch.current = NovelDefaultsConfigGlitch.defaults,
  );
  for (final ko in [false, true]) {
    testWidgets('TTS controls localize, enable and save ($ko)', (tester) async {
      final store = _Store();
      final container = ProviderContainer(
        overrides: [
          novelDefaultsGlitchProvider.overrideWith(
            () => NovelDefaultsNotifierGlitch(store),
          ),
        ],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            locale: Locale(ko ? 'ko' : 'en'),
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const Scaffold(body: NovelTtsTilesGlitch()),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.text(ko ? 'TTS 다음 회차 연속 듣기' : 'TTS continue to next chapter'),
        findsOneWidget,
      );
      expect(
        find.text(ko ? 'TTS 연속 듣기 대기' : 'TTS continuous playback delay'),
        findsOneWidget,
      );
      ShioriSliderRow slider() => tester.widget(find.byType(ShioriSliderRow));
      expect(slider().onChanged, isNull);
      expect(slider().subtitle, isNull);
      expect(
        tester
            .widgetList<ShioriSwitchRow>(find.byType(ShioriSwitchRow))
            .map((row) => row.subtitle),
        [null, null],
      );
      expect(
        find.text(ko ? 'TTS 백그라운드 재생' : 'TTS background playback'),
        findsOneWidget,
      );
      expect(store.saved.ttsBackground, isFalse);
      await tester.tap(
        find.byKey(const ValueKey('glitch-novel-tts-background')),
      );
      await tester.pumpAndSettle();
      expect(store.saved.ttsBackground, isTrue);
      await tester.tap(
        find.byKey(const ValueKey('glitch-novel-tts-auto-next')),
      );
      await tester.pumpAndSettle();
      expect(store.saved.ttsAutoNext, isTrue);
      expect(slider().onChanged, isNotNull);
      expect(slider().min, 0);
      expect(slider().max, 10);
      expect(slider().divisions, 10);
      slider().onChanged!(3);
      await tester.pumpAndSettle();
      expect(store.saved.ttsNextDelaySeconds, 3);
      expect(find.text(ko ? '3초' : '3s'), findsOneWidget);
      await tester.tap(
        find.byKey(const ValueKey('glitch-novel-tts-auto-next')),
      );
      await tester.pumpAndSettle();
      expect(slider().onChanged, isNull);
      expect(store.saved.ttsNextDelaySeconds, 3);
    });
  }
}
