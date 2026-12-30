import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/glitch/modules/reader_common/translation_summary_glitch.dart';
import 'package:mangayomi/glitch/modules/reader_common/page_translate_settings_glitch.dart';

import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

class NovelReaderSettingsGlitch extends StatelessWidget {
  const NovelReaderSettingsGlitch({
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
          PageTranslateTilesGlitch(mangaId: mangaId, novel: true),
          TranslationSummaryTileGlitch(
            chapter: chapter,
            page: page,
            novel: true,
          ),
        ],
      ),
    ),
  );
}
