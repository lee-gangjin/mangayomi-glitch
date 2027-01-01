import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/modules/manga/detail/widgets/download_quick_menu.dart';
import 'package:mangayomi/modules/manga/download/download_page_widget.dart';
import 'package:mangayomi/providers/l10n_providers.dart';

import 'episode_sort_glitch.dart';

class TvEpisodeToolsGlitch extends StatelessWidget {
  const TvEpisodeToolsGlitch({super.key, required this.manga, this.onDownload});

  final Manga manga;
  final Future<void> Function(BuildContext, List<Chapter>)? onDownload;

  @override
  Widget build(BuildContext context) => Wrap(
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      EpisodeSortGlitch(mangaId: manga.id!),
      if (!(manga.isLocalArchive ?? false) && onDownload != null)
        DownloadQuickMenu(
          itemType: manga.itemType,
          manga: manga,
          onDownload: onDownload!,
        ),
      IconButton(
        tooltip: context.l10n.download_queue,
        icon: const Icon(Icons.downloading),
        onPressed: () => context.push('/downloadQueue'),
      ),
    ],
  );
}

class TvEpisodeDownloadRowGlitch extends StatelessWidget {
  const TvEpisodeDownloadRowGlitch({
    super.key,
    required this.chapter,
    required this.enabled,
    required this.child,
  });

  final Chapter chapter;
  final bool enabled;
  final Widget child;

  @override
  Widget build(BuildContext context) => !enabled
      ? child
      : Row(
          children: [
            Expanded(child: child),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: ChapterPageDownload(chapter: chapter),
            ),
          ],
        );
}
