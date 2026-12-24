import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/glitch/providers/download_ahead_glitch.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/download.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/modules/manga/download/providers/download_provider.dart';
import 'package:mangayomi/repositories/chapter_repository.dart';
import 'package:mangayomi/repositories/download_repository.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:mangayomi/utils/extensions/manga_extensions.dart';

int downloadAheadCountGlitch(
  Manga? manga, {
  required int comic,
  required int novel,
  required int anime,
}) => manga == null || manga.favorite != true || (manga.isLocalArchive ?? false)
    ? 0
    : switch (manga.itemType) {
        ItemType.novel => novel,
        ItemType.anime => anime,
        ItemType.manga => comic,
      };

List<Chapter> selectDownloadAheadGlitch(
  List<Chapter> readingOrder,
  Chapter current, {
  required int count,
  required Iterable<Download> downloads,
}) {
  final index = readingOrder.indexWhere((c) => c.id == current.id);
  if (index < 0 || count <= 0) return [];
  final unavailable = {
    for (final download in downloads)
      if (download.isDownload == true || download.isStartDownload == true)
        download.id,
  };
  return [
    for (final chapter in readingOrder.skip(index + 1).take(count))
      if (chapter.isRead != true && !unavailable.contains(chapter.id)) chapter,
  ];
}

void downloadAheadGlitch(BuildContext context, int? chapterId) {
  if (chapterId == null) return;
  final ProviderContainer container;
  try {
    container = ProviderScope.containerOf(context, listen: false);
  } on StateError {
    return;
  }
  () async {
    await DownloadAheadGlitch.novel.load();
    await DownloadAheadGlitch.anime.load();
    final chapter = chapterRepository.findByIdSync(chapterId);
    if (chapter == null) return;
    if (!chapter.manga.isLoaded) chapter.manga.loadSync();
    final manga = chapter.manga.value;
    final count = downloadAheadCountGlitch(
      manga,
      comic: settingsRepository.current.downloadAheadWhileReading ?? 0,
      novel: DownloadAheadGlitch.novel.current,
      anime: DownloadAheadGlitch.anime.current,
    );
    if (count <= 0) return;
    final chapters = selectDownloadAheadGlitch(
      manga!.getChapterListForReading(),
      chapter,
      count: count,
      downloads: downloadRepository.getAll(),
    );
    for (final next in chapters) {
      final provider = downloadChapterProvider(chapter: next);
      container.invalidate(provider);
      container.read(provider);
    }
  }().catchError((Object _) {});
}
