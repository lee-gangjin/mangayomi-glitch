import 'general/widgets/novel_tts_tiles_glitch.dart';

import 'package:mangayomi/glitch/modules/reader_common/translation_cache_manager_glitch.dart';
import 'package:mangayomi/glitch/utils/locale_glitch.dart';
import 'package:mangayomi/glitch/modules/more/settings/custom_fonts_screen_glitch.dart';
import 'package:mangayomi/glitch/modules/more/settings/exit_sources_screen_glitch.dart';
import 'package:mangayomi/glitch/modules/more/settings/wireguard_screen_glitch.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:mangayomi/glitch/modules/anime/player_input_tiles_glitch.dart';

import 'chapter_number_notice_glitch.dart';

import 'package:mangayomi/glitch/modules/browse/sources/source_layout_glitch.dart';
import 'package:mangayomi/glitch/modules/manga/reader/page_translate_overlay_glitch.dart';
import 'package:mangayomi/glitch/modules/more/settings/detail_visibility_glitch.dart';
import 'package:mangayomi/glitch/modules/manga/reader/fit_resize_glitch.dart';
import 'package:mangayomi/glitch/modules/manga/reader/unfolded_margin_glitch.dart';
import 'package:mangayomi/glitch/modules/manga/reader/page_curl_tile_glitch.dart';
import 'package:mangayomi/glitch/modules/reader_common/back_dead_zone_glitch.dart';
import 'package:mangayomi/glitch/modules/manga/reader/skip_chapter_page_tile_glitch.dart';
import 'package:mangayomi/glitch/modules/main_view/menu_always_glitch.dart';
import 'package:mangayomi/glitch/providers/chrome_options_glitch.dart';
import 'package:mangayomi/glitch/utils/duo_glitch.dart';
import 'package:mangayomi/glitch/modules/manga/reader/neural_engine_tile_glitch.dart';
import 'package:mangayomi/glitch/modules/manga/reader/upscale_glitch.dart';
import 'package:mangayomi/glitch/modules/manga/reader/upscale_prefetch_glitch.dart';
import 'package:mangayomi/glitch/modules/manga/reader/translate_prefetch_glitch.dart';

import 'downloaded_works_glitch.dart';
import 'download_assistant_tile_glitch.dart';
import 'system_bars_tile_glitch.dart';
import 'reader_settings_reset_glitch.dart';

import 'package:mangayomi/glitch/modules/manga/reader/upscale_options_glitch.dart';
import 'package:mangayomi/glitch/modules/more/settings/assistant_screen_glitch.dart';
import 'package:mangayomi/glitch/modules/more/settings/cast_assistant_tile_glitch.dart';
import 'package:mangayomi/glitch/modules/manga/reader/upscale_cache_tile_glitch.dart';
import 'package:mangayomi/glitch/modules/manga/reader/upscale_limit_glitch.dart';

import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';
import 'package:shiori/shiori.dart';
import 'package:mangayomi/glitch/modules/more/settings/general/widgets/library_update_concurrency_tile_glitch.dart';
import 'package:mangayomi/glitch/modules/more/settings/general/widgets/reader_keys_tile_glitch.dart';
import 'package:mangayomi/glitch/modules/more/settings/general/widgets/page_turn_tile_glitch.dart';
import 'package:mangayomi/glitch/modules/anime/seek_hide_tile_glitch.dart';
import 'package:mangayomi/glitch/modules/more/settings/general/widgets/download_translate_tile_glitch.dart';
import 'package:mangayomi/glitch/modules/more/settings/general/widgets/ocr_compute_units_tile_glitch.dart';
import 'package:mangayomi/glitch/modules/more/settings/general/widgets/ocr_preload_tile_glitch.dart';
import 'package:mangayomi/glitch/services/translate/device_ocr_glitch.dart';
import 'package:mangayomi/glitch/modules/reader_common/novel_translation_cache_tile_glitch.dart';
import 'package:mangayomi/glitch/modules/more/settings/general/widgets/download_ahead_tile_glitch.dart';
import 'package:mangayomi/glitch/modules/more/settings/general/widgets/grid_extent_tile_glitch.dart';
import 'package:mangayomi/glitch/modules/more/settings/general/widgets/novel_defaults_tile_glitch.dart';
import 'package:mangayomi/glitch/modules/more/settings/general/widgets/tts_engine_tile_glitch.dart';
import 'package:mangayomi/glitch/providers/tts_engine_glitch.dart';
import 'package:mangayomi/glitch/modules/more/settings/general/widgets/sni_fragment_tile_glitch.dart';
import 'package:mangayomi/modules/more/widgets/list_tile_widget.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/glitch/modules/widgets/cast_glitch.dart';
import 'package:mangayomi/glitch/services/cast/controller_glitch.dart';
import 'package:mangayomi/glitch/modules/anime/video_enhance_tiles_glitch.dart';
import 'package:mangayomi/glitch/modules/anime/video_enhance_glitch.dart';

class GlitchSettingsTile extends StatelessWidget {
  const GlitchSettingsTile({super.key});

  @override
  Widget build(BuildContext context) => ListTileWidget(
    title: context.koGlitch ? '글리치' : 'Glitch',
    icon: Symbols.tune_rounded,
    onTap: () => context.push('/glitch'),
  );
}

class GlitchSectionGlitch {
  const GlitchSectionGlitch(
    this.id,
    this.ko,
    this.en,
    this.icon,
    this.children, [
    this.title,
  ]);

  final String id, ko, en;
  final IconData icon;
  final List<Widget> Function() children;
  final String Function(BuildContext context)? title;

  String label(BuildContext context) =>
      title?.call(context) ?? (context.koGlitch ? ko : en);

  static GlitchSectionGlitch? of(String id) {
    for (final section in [...all, ...upscale]) {
      if (section.id == id) return section;
    }
    return null;
  }

  static final all = <GlitchSectionGlitch>[
    GlitchSectionGlitch(
      'upscale',
      '업스케일',
      'Upscale',
      Symbols.high_quality_rounded,
      () => [for (final section in upscale) GlitchSectionTileGlitch(section)],
    ),
    GlitchSectionGlitch(
      'translate',
      '번역',
      'Translation',
      Symbols.translate_rounded,
      () => [
        const PageTranslateTilesGlitch.common(),
        const TranslationCacheManagerTileGlitch(),
        const NovelTranslationCacheTileGlitch(),
        Builder(
          builder: (context) => ShioriSettingsGroup(
            title: context.koGlitch ? '만화' : 'Manga',
            children: [
              const PageTranslateTilesGlitch.manga(),
              if (deviceOcrPlatformGlitch) const OcrComputeUnitsTileGlitch(),
              if (deviceOcrPlatformGlitch)
                const OcrComputeUnitsTileGlitch(decode: true),
              if (deviceOcrPlatformGlitch) const OcrPreloadTileGlitch(),
              const TranslatePrefetchAmountTileGlitch(),
              const DownloadTranslateTileGlitch(),
            ],
          ),
        ),
      ],
    ),
    GlitchSectionGlitch(
      'reader',
      '',
      '',
      Symbols.chrome_reader_mode_rounded,
      () => [
        const FitResizeTileGlitch(),
        const UnfoldedMarginTileGlitch(),
        const SkipChapterPageTileGlitch(),
        const PageCurlTileGlitch(),
        const ChromeOptionTileGlitch(ChromeOptionGlitch.adaptiveGround),
        const BackDeadZoneTileGlitch(),
        if (Platform.isAndroid) const ReaderKeysTilesGlitch(),
        if (Platform.isAndroid) const SystemBarsTileGlitch(),
      ],
      (context) => context.l10n.reader,
    ),
    GlitchSectionGlitch(
      'player',
      '플레이어',
      'Player',
      Symbols.play_circle_rounded,
      () => const [
        VideoEnhanceTileGlitch(VideoEnhanceGlitch.overlay),
        SeekHideTileGlitch(),
        PlayerInputTilesGlitch(),
      ],
    ),
    GlitchSectionGlitch(
      'novel',
      '소설',
      'Novel',
      Symbols.menu_book_rounded,
      () => [
        const NovelDefaultsTilesGlitch(),
        const PageTurnTileGlitch(),
        const CustomFontsTileGlitch(),
        if (ttsEnginePlatformGlitch) const TtsEngineTileGlitch(),
        const NovelTtsTilesGlitch(),
      ],
    ),
    GlitchSectionGlitch(
      'browse',
      '탐색',
      'Browse',
      Symbols.explore_rounded,
      () => const [
        BrowseRecentTileGlitch(),
        BrowseSwapPopularLatestTileGlitch(),
      ],
    ),
    GlitchSectionGlitch(
      'navigation',
      '내비게이션',
      'Navigation',
      Symbols.menu_rounded,
      () => [
        const ChromeOptionTileGlitch(ChromeOptionGlitch.menuAlways),
        if (DuoGlitch.current)
          const ChromeOptionTileGlitch(ChromeOptionGlitch.duoReaderRail),
      ],
    ),
    GlitchSectionGlitch(
      'library',
      '보관함',
      'Library',
      Symbols.collections_bookmark_rounded,
      () => const [
        LibraryUpdateConcurrencyTileGlitch(),
        DetailVisibilityTileGlitch(),
        ChapterNumberNoticeTileGlitch(),
        GridExtentTileGlitch(),
      ],
    ),
    GlitchSectionGlitch(
      'downloads',
      '다운로드',
      'Downloads',
      Symbols.download_rounded,
      () => [
        const DownloadedWorksTileGlitch(),
        const DownloadAheadTileGlitch.manga(),
        const DownloadAheadTileGlitch.novel(),
        const DownloadAheadTileGlitch.anime(),
        const DownloadAssistantTileGlitch(),
      ],
    ),
    GlitchSectionGlitch(
      'network',
      '네트워크',
      'Network',
      Symbols.lan_rounded,
      () => const [
        SniFragmentTileGlitch(),
        IgnoreCertificateErrorsTileGlitch(),
        WireguardTileGlitch(),
        ExitSourcesTileGlitch(),
      ],
    ),
    if (castSupportedGlitch)
      GlitchSectionGlitch(
        'cast',
        '크롬캐스트',
        'Chromecast',
        Symbols.cast_rounded,
        () => const [CastSettingsTileGlitch(), CastAssistantTileGlitch()],
      ),
  ];

  static final upscale = <GlitchSectionGlitch>[
    GlitchSectionGlitch(
      'upscale-manga',
      '만화',
      'Manga',
      Symbols.menu_book_rounded,
      () => const [
        MangaUpscaleTileGlitch(),
        NeuralEngineTileGlitch(),
        UpscalePrefetchAmountTileGlitch(),
        DownloadUpscaleTileGlitch(),
        UpscaleMaxPixelsTileGlitch(),
        UpscaleOptionTileGlitch(UpscaleOptionGlitch.label),
        UpscaleOptionTileGlitch(UpscaleOptionGlitch.downloadLabel),
        UpscaleOptionTileGlitch(UpscaleOptionGlitch.queue),
        UpscaleCacheTileGlitch(),
      ],
    ),
    GlitchSectionGlitch(
      'upscale-anime',
      '애니',
      'Anime',
      Symbols.movie_rounded,
      () => const [VideoUpscaleTilesGlitch()],
    ),
  ];
}

class GlitchSettingsScreen extends StatelessWidget {
  const GlitchSettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final ko = context.koGlitch;
    return Scaffold(
      appBar: AppBar(title: Text(ko ? '글리치' : 'Glitch')),
      body: SingleChildScrollView(
        padding: pageInsets(context),
        child: ShioriSettingsGroup(
          children: [
            ListTileWidget(
              title: ko ? '라이브싱크' : 'Live Sync',
              icon: Symbols.sync_rounded,
              onTap: () => context.push('/glitchLiveSync'),
            ),
            const GlitchAssistantTile(),
            ListTileWidget(
              title: 'AI API',
              icon: Symbols.key_rounded,
              onTap: () => context.push('/glitchAiApi'),
            ),
            ListTileWidget(
              title: ko ? '모델 설정' : 'Model settings',
              icon: Symbols.deployed_code_rounded,
              onTap: () => context.push('/glitchModels'),
            ),
            for (final section in GlitchSectionGlitch.all)
              GlitchSectionTileGlitch(section),
            const ReaderSettingsResetTileGlitch(),
          ],
        ),
      ),
    );
  }
}

class GlitchSectionScreenGlitch extends StatelessWidget {
  const GlitchSectionScreenGlitch(this.id, {super.key});

  final String id;

  @override
  Widget build(BuildContext context) {
    final section = GlitchSectionGlitch.of(id);
    return Scaffold(
      appBar: AppBar(title: Text(section?.label(context) ?? id)),
      body: SingleChildScrollView(
        padding: pageInsets(context),
        child: ShioriSettingsGroup(children: section?.children() ?? const []),
      ),
    );
  }
}

class GlitchSectionTileGlitch extends StatelessWidget {
  const GlitchSectionTileGlitch(this.section, {super.key});

  final GlitchSectionGlitch section;

  @override
  Widget build(BuildContext context) => ListTileWidget(
    key: ValueKey('glitch-section-${section.id}'),
    title: section.label(context),
    icon: section.icon,
    onTap: () => context.push('/glitchSection', extra: section.id),
  );
}
