import 'widgets/novel_boundary_theme_glitch.dart';

import 'package:material_ui/material_ui.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/modules/manga/reader/widgets/chapter_transition_page.dart';

class NovelChapterBoundaryPageGlitch extends StatelessWidget {
  const NovelChapterBoundaryPageGlitch({
    super.key,
    required this.leading,
    required this.chapter,
    required this.previous,
    required this.next,
    required this.mangaName,
    required this.readerMode,
    required this.onProceed,
  });

  final bool leading;
  final Chapter chapter;
  final Chapter? previous, next;
  final String mangaName;
  final ReaderMode readerMode;
  final void Function(bool next) onProceed;

  @override
  Widget build(BuildContext context) {
    if (leading && previous == null) return const SizedBox.shrink();
    return NovelBoundaryThemeGlitch(
      child: ChapterTransitionPage(
        onPreviousGlitch: leading ? () => onProceed(false) : null,
        onNextGlitch: leading ? null : () => onProceed(true),
        currentChapter: leading ? previous! : chapter,
        nextChapter: leading ? chapter : next,
        mangaName: mangaName,
        readerMode: readerMode,
      ),
    );
  }
}
