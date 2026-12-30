import 'package:mangayomi/glitch/modules/reader_common/translation_cache_manager_glitch.dart';
import 'package:mangayomi/glitch/utils/locale_glitch.dart';
import 'package:mangayomi/utils/platform_utils.dart';

import 'package:mangayomi/glitch/modules/manga/reader/page_translate_overlay_glitch.dart';
import 'package:mangayomi/glitch/modules/manga/reader/neural_engine_tile_glitch.dart';
import 'package:mangayomi/glitch/modules/manga/reader/upscale_glitch.dart';
import 'package:mangayomi/glitch/modules/manga/reader/upscale_prefetch_glitch.dart';
import 'package:mangayomi/glitch/modules/manga/reader/translate_prefetch_glitch.dart';

import 'package:mangayomi/glitch/modules/manga/reader/upscale_options_glitch.dart';
import 'package:mangayomi/glitch/modules/more/settings/assistant_screen_glitch.dart';
import 'package:mangayomi/glitch/modules/more/settings/cast_assistant_tile_glitch.dart';
import 'package:mangayomi/glitch/modules/manga/reader/upscale_cache_tile_glitch.dart';
import 'package:mangayomi/glitch/modules/manga/reader/upscale_limit_glitch.dart';

import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';
import 'package:shiori/shiori.dart';
import 'package:mangayomi/glitch/modules/more/settings/general/widgets/download_translate_tile_glitch.dart';
import 'package:mangayomi/glitch/modules/more/settings/general/widgets/ocr_compute_units_tile_glitch.dart';
import 'package:mangayomi/glitch/modules/more/settings/general/widgets/ocr_preload_tile_glitch.dart';
import 'package:mangayomi/glitch/services/translate/device_ocr_glitch.dart';
import 'package:mangayomi/glitch/modules/reader_common/novel_translation_cache_tile_glitch.dart';
import 'package:mangayomi/modules/more/widgets/list_tile_widget.dart';
import 'package:mangayomi/glitch/modules/widgets/cast_glitch.dart';
import 'package:mangayomi/glitch/services/cast/controller_glitch.dart';
import 'package:mangayomi/glitch/modules/anime/video_enhance_tiles_glitch.dart';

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
