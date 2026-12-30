import 'package:mangayomi/glitch/repositories/live_sync_journal_glitch.dart'; // GLITCH
import 'dart:async';

import 'package:isar_community/isar.dart';
import 'package:mangayomi/repositories/db.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/history.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/repositories/db_write_queue.dart';

class HistoryRepository {
  History? findByMangaId(int mangaId) =>
      isar.historys.where().mangaIdEqualTo(mangaId).findFirstSync();

  bool isEmptyForManga(int? mangaId) => mangaId == null
      ? true
      : isar.historys.where().mangaIdEqualTo(mangaId).isEmptySync();

  History? findFirstByMangaId(int? mangaId) => mangaId == null
      ? null
      : isar.historys.where().mangaIdEqualTo(mangaId).findFirstSync();

  History? findByChapterId(int? chapterId) => chapterId == null
      ? null
      : isar.historys.where().chapterIdEqualTo(chapterId).findFirstSync();

  History? getLatestHistory([ItemType? itemType]) {
    if (itemType == null) {
      return isar.historys
          .filter()
          .chapterIdIsNotNull()
          .sortByDateDesc()
          .findFirstSync();
    }
    return isar.historys
        .filter()
        .chapterIdIsNotNull()
        .and()
        .group(
          (q) => q
              .itemTypeEqualTo(itemType)
              .or()
              .chapter((q) => q.manga((q) => q.itemTypeEqualTo(itemType))),
        )
        .sortByDateDesc()
        .findFirstSync();
  }

  List<History> getAll() => isar.historys.filter().idIsNotNull().findAllSync();

  History? getByClientId(int clientId) {
    final sent = isar.historys
        .where()
        .clientIdEqualTo(clientId)
        .findFirstSync();
    return sent != null && sent.id! <= clientId
        ? sent
        : isar.historys.getSync(clientId) ?? sent;
  }

  // Async twin, for callers already inside an async writeTxn/writeTransactionAsync
  // — Isar rejects a sync findAllSync() call from inside an async transaction.
  Future<List<History>> getAllAsync() =>
      isar.historys.filter().idIsNotNull().findAll();

  Stream<List<History>> watchByItemType(ItemType itemType) => isar.historys
      .filter()
      .idIsNotNull()
      .and()
      .chapter((q) => q.manga((q) => q.itemTypeEqualTo(itemType)))
      .watch(fireImmediately: true);

  // idIsNotNull() removed — every Isar document has a non-null id.
  // The itemType hash-index on History + the link traversal does the filtering.
  Stream<List<History>> watchByItemTypeAndSearch(
    ItemType itemType,
    String search,
  ) => isar.historys
      .filter()
      .chapter(
        (q) => q.manga(
          (q) => q
              .itemTypeEqualTo(itemType)
              .and()
              .nameContains(search, caseSensitive: false),
        ),
      )
      .watch(fireImmediately: true);

  Future<List<Id>> getIdsByItemType(ItemType itemType) => isar.historys
      .filter()
      .chapter((q) => q.manga((q) => q.itemTypeEqualTo(itemType)))
      .idProperty()
      .findAll();

  Future<List<int?>> getReadingTimesByItemType(ItemType itemType) => isar
      .historys
      .filter()
      .itemTypeEqualTo(itemType)
      .readingTimeSecondsProperty()
      .findAll();

  List<History> getAllByMangaId(int? mangaId) => mangaId == null
      ? const []
      : isar.historys.where().mangaIdEqualTo(mangaId).findAllSync();

  int countByMangaIds(List<int> mangaIds) => isar.historys
      .filter()
      .anyOf(mangaIds, (q, id) => q.mangaIdEqualTo(id))
      .countSync();

  List<History> getAllByMangaIdSortedByDate(int? mangaId) =>
      isar.historys.filter().mangaIdEqualTo(mangaId).sortByDate().findAllSync();

  // Stamps updatedAt for callers that just want to persist a mutated History
  // they already hold, without setting the timestamp themselves. Also saves
  // its chapter link, since every current caller needs that too.
  Future<void> save(History history) => dbWriteQueue.run(() {
    isar.writeTxnSync(() {
      history.updatedAt = DateTime.now().millisecondsSinceEpoch;
      isar.historys.liveGlitch.putSync(history);
      history.chapter.saveSync();
    });
  });

  Future<void> deleteAll(List<int> ids) =>
      dbWriteQueue.run(() => isar.writeTxn(() => isar.historys.liveGlitch.deleteAll(ids)));

  Future<void> delete(int id) => dbWriteQueue.run(() {
    isar.writeTxnSync(() {
      isar.historys.liveGlitch.deleteSync(id);
    });
  });

  // Sync primitives below are for callers already inside a write transaction
  // opened by transaction()/writeTransaction() — they don't queue on their own.

  void deleteSync(int id) => isar.historys.liveGlitch.deleteSync(id);

  void putSync(History history) => isar.historys.liveGlitch.putSync(history);

  void putAllSync(List<History> histories) =>
      isar.historys.liveGlitch.putAllSync(histories);

  void clearSync() => isar.historys.liveGlitch.clearSync();

  Future<int> putAsync(History history) => isar.historys.liveGlitch.put(history);

  Future<bool> deleteAsync(int id) => isar.historys.liveGlitch.delete(id);

  // Escape hatch for history-rooted transactions too specific to name.
  Future<T> transaction<T>(FutureOr<T> Function() body) =>
      dbWriteQueue.run(body);

  // Same, but opens the write transaction too, so callers never touch isar.
  Future<T> writeTransaction<T>(T Function() body) =>
      dbWriteQueue.run(() => isar.writeTxnSync(body));

  Future<T> writeTransactionAsync<T>(Future<T> Function() body) =>
      dbWriteQueue.run(() => isar.writeTxn(body));
}

final historyRepository = HistoryRepository();

// GLITCH
typedef HistoryDataGlitch = ({
  List<History> entries,
  Map<int, Chapter> chapters,
  Map<int, Manga> mangas,
});

Future<HistoryDataGlitch> readHistoryData((ItemType, String) key) async {
      final db = isar;
      final entries = await db.historys
          .filter()
          .chapter(
            (q) => q.manga(
              (q) => q
                  .itemTypeEqualTo(key.$1)
                  .nameContains(key.$2, caseSensitive: false),
            ),
          )
          .findAll();
      return resolveHistoryDataGlitch(db, entries);

}

List<Stream<void>> watchHistoryChanges() => [
  isar.historys.watchLazy(),
  isar.mangas.watchLazy(),
  isar.chapters.watchLazy(),
];

Future<HistoryDataGlitch> resolveHistoryDataGlitch(
  Isar db,
  List<History> entries,
) => db.txn(() async {
  final chapters = <int, Chapter>{};
  for (final c in await db.chapters.getAll(
    entries.map((e) => e.chapterId).whereType<int>().toSet().toList(),
  )) {
    if (c != null) chapters[c.id!] = c;
  }
  final mangas = <int, Manga>{};
  for (final m in await db.mangas.getAll(
    chapters.values.map((c) => c.mangaId).whereType<int>().toSet().toList(),
  )) {
    if (m != null) mangas[m.id!] = m;
  }
  return (
    entries: entries
        .where((e) => mangas.containsKey(chapters[e.chapterId]?.mangaId))
        .toList(),
    chapters: chapters,
    mangas: mangas,
  );
});
