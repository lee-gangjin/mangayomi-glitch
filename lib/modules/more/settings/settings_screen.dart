import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:mangayomi/modules/main_view/providers/tv_mode_provider.dart';
import 'package:mangayomi/providers/reader_state_provider.dart';
import 'package:mangayomi/modules/more/settings/settings_search.dart';
import 'package:mangayomi/modules/more/widgets/list_tile_widget.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:mangayomi/modules/reader_common/translation_cache_manager_glitch.dart';
import 'package:mangayomi/utils/locale_glitch.dart';
import 'package:mangayomi/modules/manga/reader/page_translate_overlay_glitch.dart';
import 'package:mangayomi/modules/manga/reader/neural_engine_tile_glitch.dart';
import 'package:mangayomi/modules/manga/reader/upscale_glitch.dart';
import 'package:mangayomi/modules/manga/reader/upscale_prefetch_glitch.dart';
import 'package:mangayomi/modules/manga/reader/translate_prefetch_glitch.dart';
import 'package:mangayomi/modules/manga/reader/upscale_options_glitch.dart';
import 'package:mangayomi/modules/more/settings/assistant_screen_glitch.dart';
import 'package:mangayomi/modules/more/settings/cast_assistant_tile_glitch.dart';
import 'package:mangayomi/modules/manga/reader/upscale_cache_tile_glitch.dart';
import 'package:mangayomi/modules/manga/reader/upscale_limit_glitch.dart';
import 'package:mangayomi/modules/more/settings/general/widgets/download_translate_tile_glitch.dart';
import 'package:mangayomi/modules/more/settings/general/widgets/ocr_compute_units_tile_glitch.dart';
import 'package:mangayomi/modules/more/settings/general/widgets/ocr_preload_tile_glitch.dart';
import 'package:mangayomi/services/translate/device_ocr_glitch.dart';
import 'package:mangayomi/modules/reader_common/novel_translation_cache_tile_glitch.dart';
import 'package:mangayomi/modules/widgets/cast_glitch.dart';
import 'package:mangayomi/services/cast/controller_glitch.dart';
import 'package:mangayomi/modules/anime/video_enhance_tiles_glitch.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = l10nLocalizations(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n!.settings),
        actions: [
          IconButton(
            tooltip: l10n.search_settings,
            onPressed: () => showSearch(
              context: context,
              delegate: SettingsSearchDelegate(l10n),
            ),
            icon: const Icon(Symbols.search_rounded),
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: pageInsets(context),
        child: Column(
          children: [
            ShioriSettingsGroup(
              title: l10n.group_app,
              children: [
                ListTileWidget(
                  autofocus: isTv,
                  title: l10n.general,
                  subtitle: l10n.settings_general_summary,
                  icon: Symbols.tune_rounded,
                  onTap: () => context.push('/general'),
                ),
                ListTileWidget(
                  title: l10n.appearance,
                  subtitle: l10n.settings_appearance_summary,
                  icon: Symbols.palette_rounded,
                  onTap: () => context.push('/appearance'),
                ),
                if (!Platform.isLinux)
                  ListTileWidget(
                    title: l10n.security,
                    subtitle: l10n.settings_security_summary,
                    icon: Symbols.security_rounded,
                    onTap: () => context.push('/security'),
                  ),
              ],
            ),
            // The readers and the player follow the libraries shown: one
            // that is hidden takes its settings with it. The anime-only TV
            // layout drops the readers and keeps the player (#1069).
            Consumer(
              builder: (context, ref, _) {
                final animeOnly = ref.watch(animeOnlyTvModeProvider);
                final hiddenItems = ref.watch(hideItemsStateProvider);
                return ShioriSettingsGroup(
                  title: l10n.group_reading_watching,
                  children: [
                    if (!animeOnly && !hiddenItems.contains("/MangaLibrary"))
                      ListTileWidget(
                        title: l10n.reader,
                        subtitle: l10n.reader_subtitle,
                        icon: Symbols.chrome_reader_mode_rounded,
                        onTap: () => context.push('/readerMode'),
                      ),
                    if (!animeOnly && !hiddenItems.contains("/NovelLibrary"))
                      ListTileWidget(
                        title: l10n.novel_reader,
                        subtitle: l10n.settings_novel_reader_summary,
                        icon: Symbols.menu_book_rounded,
                        onTap: () => context.push('/novelReaderMode'),
                      ),
                    if (!hiddenItems.contains("/AnimeLibrary"))
                      ListTileWidget(
                        title: l10n.player,
                        subtitle: l10n.settings_player_summary,
                        icon: Symbols.play_circle_rounded,
                        onTap: () => context.push('/playerOverview'),
                      ),
                    GlitchSectionTileGlitch(
                      GlitchSectionGlitch.upscaleRoot,
                    ), // GLITCH
                    // Where a keyboard can be found, its keys.
                    if (isDesktop)
                      ListTileWidget(
                        title: l10n.keyboard_shortcuts,
                        subtitle: l10n.settings_keyboard_shortcuts_summary,
                        icon: Symbols.keyboard_rounded,
                        onTap: () => context.push('/keyboardShortcuts'),
                      ),
                    ListTileWidget(
                      title: l10n.downloads,
                      subtitle: l10n.settings_downloads_summary,
                      icon: Symbols.download_rounded,
                      onTap: () => context.push('/downloads'),
                    ),
                  ],
                );
              },
            ),
            ShioriSettingsGroup(
              title: l10n.group_sources_services,
              children: [
                ListTileWidget(
                  title: l10n.browse,
                  subtitle: l10n.settings_browse_summary,
                  icon: Symbols.explore_rounded,
                  onTap: () => context.push('/browseS'),
                ),
                ListTileWidget(
                  title: l10n.tracking,
                  subtitle: l10n.settings_tracking_summary,
                  icon: Symbols.sync_rounded,
                  onTap: () => context.push('/track'),
                ),
                ListTileWidget(
                  title: l10n.syncing,
                  subtitle: l10n.settings_syncing_summary,
                  icon: Symbols.cloud_sync_rounded,
                  onTap: () => context.push('/sync'),
                ),
                ...serviceSettingsGlitch, // GLITCH
              ],
            ),
            aiSettingsGlitch(context), // GLITCH
          ],
        ),
      ),
    );
  }
}

class GlitchSectionGlitch {
  const GlitchSectionGlitch(
    this.id,
    this.ko,
    this.en,
    this.icon,
    this.children,
  );

  final String id, ko, en;
  final IconData icon;
  final List<Widget> Function() children;

  String label(BuildContext context) => context.koGlitch ? ko : en;

  static GlitchSectionGlitch? of(String id) {
    for (final section in [
      upscaleRoot,
      translate,
      if (castSupportedGlitch) cast,
      ...upscale,
    ]) {
      if (section.id == id) return section;
    }
    return null;
  }

  static final translate = GlitchSectionGlitch(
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
  );

  static final upscaleRoot = GlitchSectionGlitch(
    'upscale',
    '업스케일',
    'Upscale',
    Symbols.high_quality_rounded,
    () => [for (final section in upscale) GlitchSectionTileGlitch(section)],
  );

  static final cast = GlitchSectionGlitch(
    'cast',
    '크롬캐스트',
    'Chromecast',
    Symbols.cast_rounded,
    () => const [CastSettingsTileGlitch(), CastAssistantTileGlitch()],
  );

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

List<Widget> get serviceSettingsGlitch => [
  if (castSupportedGlitch) GlitchSectionTileGlitch(GlitchSectionGlitch.cast),
];

Widget aiSettingsGlitch(BuildContext context) => ShioriSettingsGroup(
  title: 'AI',
  children: [
    ListTileWidget(
      title: context.koGlitch ? 'AI 키' : 'AI keys',
      icon: Symbols.key_rounded,
      onTap: () => context.push('/glitchAiApi'),
    ),
    ListTileWidget(
      title: context.koGlitch ? '모델' : 'Models',
      icon: Symbols.deployed_code_rounded,
      onTap: () => context.push('/glitchModels'),
    ),
    GlitchSectionTileGlitch(GlitchSectionGlitch.translate),
    const GlitchAssistantTile(),
  ],
);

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
