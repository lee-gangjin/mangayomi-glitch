import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/glitch/modules/reader_common/translation_summary_glitch.dart';
import 'package:mangayomi/glitch/utils/locale_glitch.dart';

import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';
import 'package:mangayomi/glitch/modules/main_view/menu_always_glitch.dart';
import 'package:mangayomi/glitch/providers/chrome_options_glitch.dart';
import 'package:mangayomi/glitch/utils/duo_glitch.dart';
import 'package:mangayomi/glitch/modules/manga/reader/fit_resize_glitch.dart';
import 'package:mangayomi/glitch/modules/manga/reader/upscale_glitch.dart';
import 'package:mangayomi/glitch/modules/manga/reader/upscale_prefetch_glitch.dart';
import 'package:mangayomi/glitch/modules/manga/reader/translate_prefetch_glitch.dart';
import 'package:mangayomi/glitch/modules/manga/reader/upscale_options_glitch.dart';
import 'package:mangayomi/glitch/modules/manga/reader/upscale_limit_glitch.dart';
import 'package:mangayomi/glitch/modules/manga/reader/upscale_cache_tile_glitch.dart';
import 'package:mangayomi/glitch/modules/manga/reader/page_translate_overlay_glitch.dart';
import 'package:mangayomi/glitch/modules/more/settings/general/widgets/reader_keys_tile_glitch.dart';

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
  Widget build(BuildContext context) {
    final ko = context.koGlitch;
    return Material(
      type: MaterialType.transparency,
      child: Padding(
        padding: const EdgeInsets.all(ShioriSpace.s12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ShioriSettingsGroup(
              title: ko ? '업스케일' : 'Upscale',
              children: [
                MangaUpscaleTileGlitch(mangaId: mangaId),
                const UpscalePrefetchAmountTileGlitch(),
                const UpscaleMaxPixelsTileGlitch(),
                const UpscaleOptionTileGlitch(UpscaleOptionGlitch.label),
                const UpscaleOptionTileGlitch(UpscaleOptionGlitch.queue),
                const UpscaleCacheTileGlitch(),
              ],
            ),
            ShioriSettingsGroup(
              title: ko ? '번역' : 'Translation',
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
            ShioriSettingsGroup(
              title: ko ? '표시·입력' : 'Display & input',
              children: [
                const FitResizeTileGlitch(),
                const ChromeOptionTileGlitch(ChromeOptionGlitch.adaptiveGround),
                if (DuoGlitch.current)
                  const ChromeOptionTileGlitch(
                    ChromeOptionGlitch.duoReaderRail,
                  ),
                if (Platform.isAndroid) const ReaderKeysTilesGlitch(),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
