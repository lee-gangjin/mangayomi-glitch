import 'package:isar_community/isar.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/repositories/history_repository.dart';

Chapter? tvResumeChapterGlitch(Manga manga) {
  final history = historyRepository.findFirstByMangaId(manga.id);
  if (history != null) {
    history.chapter.loadSync();
    final chapter = history.chapter.value;
    if (chapter != null) return chapter;
  }
  return manga.chapters.isAttached
      ? manga.chapters.filter().findFirstSync()
      : manga.chapters.firstOrNull;
}
