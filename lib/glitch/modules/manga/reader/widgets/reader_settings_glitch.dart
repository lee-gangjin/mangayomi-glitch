import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/glitch/modules/reader_common/translation_summary_glitch.dart';

import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';
import 'package:mangayomi/glitch/modules/manga/reader/upscale_glitch.dart';
import 'package:mangayomi/glitch/modules/manga/reader/upscale_prefetch_glitch.dart';
import 'package:mangayomi/glitch/modules/manga/reader/translate_prefetch_glitch.dart';
import 'package:mangayomi/glitch/modules/manga/reader/upscale_options_glitch.dart';
import 'package:mangayomi/glitch/modules/manga/reader/upscale_limit_glitch.dart';
import 'package:mangayomi/glitch/modules/manga/reader/upscale_cache_tile_glitch.dart';
import 'package:mangayomi/glitch/modules/reader_common/page_translate_settings_glitch.dart';

class MangaReaderSettingsGlitch extends StatelessWidget {
  const MangaReaderSettingsGlitch({
    super.key,
    this.mangaId,
    this.chapter,
    this.page = 0,
  });
  final int? mangaId;
  final Chapter? chapter;
  final int page;

  @override
  Widget build(BuildContext context) => Material(
    type: MaterialType.transparency,
    child: Padding(
      padding: const EdgeInsets.all(ShioriSpace.s12),
      child: ShioriSettingsGroup(
        children: [
          PageTranslateTilesGlitch(mangaId: mangaId),
          TranslationSummaryTileGlitch(
            chapter: chapter,
            page: page,
            novel: false,
          ),
          const TranslatePrefetchAmountTileGlitch(),
        ],
      ),
    ),
  );
}

class MangaUpscaleSettingsGlitch extends StatelessWidget {
  const MangaUpscaleSettingsGlitch({super.key, this.mangaId});
  final int? mangaId;

  @override
  Widget build(BuildContext context) => Material(
    type: MaterialType.transparency,
    child: Padding(
      padding: const EdgeInsets.all(ShioriSpace.s12),
      child: ShioriSettingsGroup(
        children: [
          MangaUpscaleTileGlitch(mangaId: mangaId),
          const UpscalePrefetchAmountTileGlitch(),
          const UpscaleMaxPixelsTileGlitch(),
          const UpscaleOptionTileGlitch(UpscaleOptionGlitch.label),
          const UpscaleOptionTileGlitch(UpscaleOptionGlitch.queue),
          const UpscaleCacheTileGlitch(),
        ],
      ),
    ),
  );
}
