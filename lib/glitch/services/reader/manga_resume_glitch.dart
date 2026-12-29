import 'dart:async';

import 'package:mangayomi/glitch/services/source_read_progress_glitch.dart';

import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/repositories/settings_repository.dart';

int mangaResumePageGlitch(Chapter chapter, {required bool incognito}) {
  if (incognito || (chapter.isRead != true && chapter.lastPageRead == '1')) {
    return 0;
  }
  final page = int.tryParse(chapter.lastPageRead ?? '');
  if (chapter.isRead != true && page != null && page > 0) return page - 1;
  if (chapter.isRead != true && chapter.readUpdatedAtGlitch != null) return 0;
  for (final saved
      in settingsRepository.current.chapterPageIndexList ??
          <ChapterPageIndex>[]) {
    if (saved.chapterId == chapter.id) return saved.index ?? 0;
  }
  return 0;
}

void saveCompletedMangaPageGlitch(
  Chapter chapter,
  int index, {
  required bool save,
  required bool incognito,
  SourceReaderSessionGlitch? sourceSession,
  int pages = 0,
}) {
  if (!save || incognito || chapter.isRead != true || index < 0) return;
  final saved = settingsRepository.updateLocalState((settings) {
    settings.chapterPageIndexList = [
      for (final saved in settings.chapterPageIndexList ?? <ChapterPageIndex>[])
        if (saved.chapterId != chapter.id) saved,
      if (index > 0)
        ChapterPageIndex()
          ..chapterId = chapter.id
          ..index = index,
    ];
  });
  if (pages > 0) {
    sourceSession?.saved(saved, chapter, index + 1, pages, const []);
  }
  unawaited(saved);
}
