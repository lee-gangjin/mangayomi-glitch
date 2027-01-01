import 'package:mangayomi/repositories/novel_translation_store_glitch.dart';
import 'dart:async';

import 'package:isar_community/isar.dart';
import 'package:mangayomi/repositories/db.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/download.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/repositories/db_write_queue.dart';
import 'package:mangayomi/repositories/chapter_consolidation.dart';

class DownloadRepository {
  Future<List<int>> getAllIds() =>
      isar.downloads.where().idProperty().findAll();

  List<Download> getAll() =>
      isar.downloads.filter().idIsNotNull().findAllSync();

  Download? getByChapterId(int? chapterId) =>
      chapterId == null ? null : isar.downloads.getSync(chapterId);

  Download? getById(int id) => isar.downloads.getSync(id);

  List<int> getDownloadedIdsAmong(List<int> chapterIds) => isar.downloads
      .where()
      .anyOf(chapterIds, (q, id) => q.idEqualTo(id))
      .filter()
      .isDownloadEqualTo(true)
      .findAllSync()
      .map((d) => d.id!)
      .toList();

  Future<int> countDownloadedByFavoriteItemType(ItemType itemType) => isar
      .downloads
      .filter()
      .chapter(
        (q) =>
            q.manga((m) => m.favoriteEqualTo(true).itemTypeEqualTo(itemType)),
      )
      .isDownloadEqualTo(true)
      .count();

  Stream<List<Download>> watchDownloadedNovelsGlitch() => isar.downloads // GLITCH
      .where()
      .isDownloadEqualTo(true)
      .filter()
      .chapter((q) => q.manga((m) => m.itemTypeEqualTo(ItemType.novel)))
      .watch(fireImmediately: true);

  Stream<List<Download>> watchDownloaded() => isar.downloads
      .where()
      .isDownloadEqualTo(true)
      .watch(fireImmediately: true);

  Stream<List<Download>> watchPendingStarted() => isar.downloads
      .filter()
      .idIsNotNull()
      .isDownloadEqualTo(false)
      .isStartDownloadEqualTo(true)
      .watch(fireImmediately: true);

  Stream<List<Download>> watchPending() => isar.downloads
      .filter()
      .idIsNotNull()
      .isDownloadEqualTo(false)
      .watch(fireImmediately: true);

  Future<List<Download>> getPendingStarted() => isar.downloads
      .filter()
      .idIsNotNull()
      .isDownloadEqualTo(false)
      .isStartDownloadEqualTo(true)
      .findAll();

  // No updatedAt stamping - Download has no such field.
  /// Atomically appends a chapter to the queue. Repeated requests preserve
  /// completed and active entries, while failed entries become retryable.
  Future<Chapter?> enqueue(Chapter chapter) => dbWriteQueue.run(() {
    return isar.writeTxnSync(() {
      final current =
          isar.chapters.getSync(chapter.id!) ??
          isar.chapters.getSync(resolveChapterAlias(isar, chapter.id!));
      if (current == null || current.mangaId != chapter.mangaId) return null;
      chapter = current;
      final existing = isar.downloads.getSync(chapter.id!);
      if (existing?.isDownload == true || existing?.isStartDownload == true) {
        return chapter;
      }
      final download =
          existing ??
          Download(
            id: chapter.id,
            total: 100,
            succeeded: 0,
            failed: 0,
            isDownload: false,
            isStartDownload: true,
          );
      download
        ..generation = DateTime.now().microsecondsSinceEpoch // GLITCH
        ..attempts = 0
        ..retryAt = 0
        ..detail = null
        ..transferPlan = null
        ..phase = 'queued'
        ..succeeded = 0
        ..failed = 0
        ..total = 100
        ..isDownload = false
        ..isStartDownload = true
        ..chapter.value = chapter;
      isar.downloads.putSync(download);
      download.chapter.saveSync();
      return chapter;
    });
  });

  Future<void> save(Download download) => dbWriteQueue.run(
    () => isar.writeTxnSync(() => isar.downloads.putSync(download)),
  );

  Future<void> delete(int id) => dbWriteQueue.run(
    () => isar.writeTxnSync(() => isar.downloads.deleteSync(id)),
  );

  Future<void> deleteAll(List<int> ids) => dbWriteQueue.run(() async {
    final novels = <(int, int)>[];
    for (var start = 0; start < ids.length; start += 512) {
      final end = start + 512 < ids.length ? start + 512 : ids.length;
      final batch = ids.sublist(start, end);
      final entries = isar.downloads.getAllSync(batch);
      final chapters = isar.chapters.getAllSync([
        for (var i = 0; i < batch.length; i++)
          if (entries[i] != null) batch[i],
      ]).whereType<Chapter>();
      final parents = isar.mangas.getAllSync({
        for (final chapter in chapters)
          if (chapter.mangaId != null) chapter.mangaId!,
      }.toList());
      final novelIds = {
        for (final parent in parents)
          if (parent?.itemType == ItemType.novel) parent!.id,
      };
      for (final chapter in chapters) {
        if (novelIds.contains(chapter.mangaId)) {
          novels.add((chapter.mangaId!, chapter.id!));
        }
      }
    }
    isar.writeTxnSync(() => isar.downloads.deleteAllSync(ids));
    for (final (mangaId, chapterId) in novels) {
      await novelTranslationStoreGlitch.removeChapter(mangaId, chapterId);
    }
  });

  // Escape hatch for download-rooted read transactions too specific to name.
  Future<T> transaction<T>(T Function() body) =>
      dbWriteQueue.run(() => isar.txnSync(body));

  // Sync primitives below are for callers already inside a write transaction
  // opened by another repository's transaction()/writeTransaction() (e.g.
  // restoreRepository) — they don't queue on their own.
  void putAllSync(List<Download> downloads) =>
      isar.downloads.putAllSync(downloads);

  void clearSync() => isar.downloads.clearSync();
}

final downloadRepository = DownloadRepository();
