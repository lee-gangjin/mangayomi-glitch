import 'package:mangayomi/l10n/l10n_delegates.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mangayomi/glitch/modules/anime/video_enhance_glitch.dart';
import 'package:mangayomi/glitch/modules/anime/video_enhance_tiles_glitch.dart';
import 'package:mangayomi/glitch/modules/manga/reader/neural_engine_tile_glitch.dart';
import 'package:mangayomi/glitch/modules/manga/reader/translate_prefetch_glitch.dart';
import 'package:mangayomi/glitch/modules/more/settings/model_settings_glitch.dart';
import 'package:mangayomi/glitch/modules/more/settings/settings_screen_glitch.dart';
import 'package:mangayomi/glitch/providers/download_translate_setting_glitch.dart';
import 'package:mangayomi/glitch/providers/ocr_preload_setting_glitch.dart';
import 'package:mangayomi/glitch/services/translate/device_ocr_glitch.dart';
import 'package:mangayomi/glitch/services/translate/page_translate_glitch.dart';
import 'package:mangayomi/glitch/services/upscale/model_store_glitch.dart';
import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:shiori/shiori.dart';

class _SavedVideo extends VideoModeSettingGlitch<VideoUpscaleModeGlitch> {
  _SavedVideo()
    : super(VideoUpscaleModeGlitch.file, VideoUpscaleModeGlitch.values);

  @override
  Future<VideoUpscaleModeGlitch> build() async =>
      VideoUpscaleModeGlitch.anime4k;
}

class _Translate extends PageTranslateNotifierGlitch {
  @override
  Future<PageTranslateSettingGlitch> build() async =>
      const PageTranslateSettingGlitch(enabled: true);
}

class _Prefetch extends TranslatePrefetchAmountGlitch {
  @override
  Future<int> build() async => 2;
}

class _OcrPreload extends OcrPreloadSettingNotifierGlitch {
  @override
  Future<bool> build() async => false;
}

class _DownloadTranslate extends DownloadTranslateSettingNotifierGlitch {
  @override
  Future<bool> build() async => false;
}

void main() {
  testWidgets('translation keeps shared rows above the Manga group', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          pageTranslateProviderGlitch.overrideWith(_Translate.new),
          translatePrefetchAmountProviderGlitch.overrideWith(_Prefetch.new),
          ocrPreloadSettingProviderGlitch.overrideWith(_OcrPreload.new),
          downloadTranslateSettingProviderGlitch.overrideWith(
            _DownloadTranslate.new,
          ),
        ],
        child: MaterialApp(
          locale: const Locale('en'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: appLocalizationsDelegates,
          home: const GlitchSectionScreenGlitch('translate'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final titles = [
      'Translator',
      'AI API',
      'Source language',
      'Translation language',
      'Reset translation cache',
      'MANGA',
      if (deviceOcrPlatformGlitch) ...[
        'Text recognition',
        'Model settings',
        'Compatible translation requests',
        'Text recognition compute unit',
        'Load device text recognition model at startup',
      ],
      'Translate ahead',
      'Translate downloads ahead',
    ];
    final tops = [
      for (final title in titles) tester.getTopLeft(find.text(title)).dy,
    ];
    expect(tops, [...tops]..sort(), reason: titles.join(' > '));
    expect(find.text('Assistant translation'), findsNothing);
    expect(find.text('Overlay translation'), findsNothing);
    expect(find.text('Translation consistency summary'), findsNothing);
    expect(find.byType(ShioriSwitchRow), findsNWidgets(3));
  });

  for (final language in ['ko', 'en']) {
    for (final brightness in Brightness.values) {
      testWidgets(
        'upscale navigation in $language/$brightness at 200 percent',
        (tester) async {
          await tester.binding.setSurfaceSize(const Size(320, 900));
          addTearDown(() => tester.binding.setSurfaceSize(null));
          final router = GoRouter(
            routes: [
              GoRoute(
                path: '/',
                builder: (_, _) => const GlitchSettingsScreen(),
              ),
              GoRoute(
                path: '/glitchSection',
                builder: (_, state) =>
                    GlitchSectionScreenGlitch(state.extra! as String),
              ),
              GoRoute(
                path: '/glitchModels',
                builder: (_, _) => const ModelSettingsScreenGlitch(),
              ),
            ],
          );
          addTearDown(router.dispose);
          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                videoUpscaleModeProviderGlitch.overrideWith(_SavedVideo.new),
                installedUpscaleModelsProviderGlitch.overrideWith(
                  (ref) async => {1},
                ),
              ],
              child: MaterialApp.router(
                routerConfig: router,
                locale: Locale(language),
                supportedLocales: AppLocalizations.supportedLocales,
                localizationsDelegates: appLocalizationsDelegates,
                theme: ThemeData(brightness: brightness),
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(context)
                      .copyWith(textScaler: const TextScaler.linear(2)),
                  child: child!,
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          final models = language == 'ko' ? '모델 설정' : 'Model settings';
          await tester.tap(find.text(models));
          await tester.pumpAndSettle();
          expect(find.byType(ModelSettingsScreenGlitch), findsOneWidget);
          expect(find.text(models), findsOneWidget);
          await tester.tap(find.byType(BackButton));
          await tester.pumpAndSettle();
          await tester.scrollUntilVisible(
            find.byKey(const ValueKey('glitch-section-upscale')),
            200,
          );
          await tester.tap(
            find.byKey(const ValueKey('glitch-section-upscale')),
          );
          await tester.pumpAndSettle();
          expect(find.text(language == 'ko' ? '만화' : 'Manga'), findsOneWidget);
          expect(find.text(language == 'ko' ? '애니' : 'Anime'), findsOneWidget);
          await tester.tap(
            find.byKey(const ValueKey('glitch-section-upscale-anime')),
          );
          await tester.pumpAndSettle();
          expect(find.byType(VideoUpscaleTilesGlitch), findsOneWidget);
          expect(
            find.text(language == 'ko' ? '기본 업스케일' : 'Default upscale'),
            findsOneWidget,
          );
          expect(find.text('Anime4K'), findsOneWidget);
          expect(find.byType(VideoEnhanceTileGlitch), findsNothing);
          expect(find.text(models), findsNothing);
          expect(tester.takeException(), isNull);
          await tester.tap(find.byType(BackButton));
          await tester.pumpAndSettle();
          await tester.tap(
            find.byKey(const ValueKey('glitch-section-upscale-manga')),
          );
          await tester.pumpAndSettle();
          expect(find.text(models), findsNothing);
          expect(find.byType(NpuPrepareTileGlitch), findsNothing);
          expect(find.byType(VideoUpscaleTilesGlitch), findsNothing);
          await tester.tap(find.byType(BackButton));
          await tester.pumpAndSettle();
          expect(find.text(language == 'ko' ? '애니' : 'Anime'), findsOneWidget);
          expect(tester.takeException(), isNull);
        },
      );
    }
  }

  test(
    'player keeps overlay and controls without duplicate enhancement menus',
    () {
      final player = GlitchSectionGlitch.of('player')!.children();
      expect(
        player.whereType<VideoEnhanceTileGlitch>().single.option,
        VideoEnhanceGlitch.overlay,
      );
      expect(player.whereType<VideoEnhanceSectionGlitch>(), isEmpty);
      expect(player.whereType<VideoUpscaleTilesGlitch>(), isEmpty);
      expect(
        GlitchSectionGlitch.all.map((s) => s.id),
        isNot(contains('upscale-anime')),
      );
    },
  );
}
