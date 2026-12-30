import 'dart:async';

import 'package:isar_community/isar.dart';
import 'package:mangayomi/repositories/db.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/update.dart';
import 'package:mangayomi/repositories/db_write_queue.dart';

class UpdateRepository {
  List<Update> getAll() => isar.updates.filter().idIsNotNull().findAllSync();

  Update? getByClientId(int clientId) {
    final sent = isar.updates.where().clientIdEqualTo(clientId).findFirstSync();
    return sent != null && sent.id! <= clientId
        ? sent
        : isar.updates.getSync(clientId) ?? sent;
  }

  Update? findByMangaIdAndChapterName(int? mangaId, String? chapterName) => isar
      .updates
      .filter()
      .mangaIdEqualTo(mangaId)
      .chapterNameEqualTo(chapterName)
      .findFirstSync();

  // Async twin, for callers already inside an async writeTxn/writeTransactionAsync
  // — Isar rejects a sync findAllSync() call from inside an async transaction.
  Future<List<Update>> getAllAsync() =>
      isar.updates.filter().idIsNotNull().findAll();

  List<Update> getAllByMangaId(int? mangaId) => mangaId == null
      ? const []
      : isar.updates.where().mangaIdEqualTo(mangaId).findAllSync();

  /// The updates of [itemType] whose chapter is still unread: what the tab's
  /// count shows, as the navigation badge counts across every type.
  Stream<List<Update>> watchUnreadByItemType(ItemType itemType) => isar.updates
      .filter()
      .chapter((q) => q.manga((q) => q.itemTypeEqualTo(itemType)))
      .chapter((c) => c.not().isReadEqualTo(true))
      .watch(fireImmediately: true);

  Future<List<Id>> getIdsByItemType(ItemType itemType) => isar.updates
      .filter()
      .idIsNotNull()
      .chapter((q) => q.manga((q) => q.itemTypeEqualTo(itemType)))
      .idProperty()
      .findAll();

  // Filter unread in the query itself — loading every linked chapter with
  // loadSync() in the builder ran N+1 sync DB reads on the always-mounted nav
  // bar for every update write.
  Stream<List<Update>> watchUnreadExcludingHiddenItemTypes({
    required bool hideManga,
    required bool hideAnime,
    required bool hideNovel,
  }) => isar.updates
      .filter()
      .optional(
        hideManga,
        (q) => q.chapter(
          (c) => c.manga((m) => m.not().itemTypeEqualTo(ItemType.manga)),
        ),
      )
      .optional(
        hideAnime,
        (q) => q.chapter(
          (c) => c.manga((m) => m.not().itemTypeEqualTo(ItemType.anime)),
        ),
      )
      .optional(
        hideNovel,
        (q) => q.chapter(
          (c) => c.manga((m) => m.not().itemTypeEqualTo(ItemType.novel)),
        ),
      )
      .chapter((c) => c.not().isReadEqualTo(true))
      .watch(fireImmediately: true);

  Stream<List<Update>> watchByMangaIds(List<int> mangaIds) => isar.updates
      .filter()
      .anyOf(mangaIds, (q, int id) => q.mangaIdEqualTo(id))
      .watch(fireImmediately: true);

  int countByMangaIds(List<int> mangaIds) => isar.updates
      .filter()
      .anyOf(mangaIds, (q, id) => q.mangaIdEqualTo(id))
      .countSync();

  Future<void> deleteAll(List<int> ids) async {
    await dbWriteQueue.run(
      () => isar.writeTxn(() => isar.updates.deleteAll(ids)),
    );
  }

  // Sync primitive below is for callers already inside a write transaction
  // opened by transaction()/writeTransaction() — it doesn't queue on its own.
  void deleteAllByMangaIdSync(int? mangaId) =>
      isar.updates.where().mangaIdEqualTo(mangaId).deleteAllSync();

  void putSync(Update update) => isar.updates.putSync(update);

  void deleteSync(int id) => isar.updates.deleteSync(id);

  void putAllSync(List<Update> updates) => isar.updates.putAllSync(updates);

  void clearSync() => isar.updates.clearSync();

  Future<void> putAllAsync(List<Update> updates) =>
      isar.updates.putAll(updates);

  Future<int> putAsync(Update update) => isar.updates.put(update);

  Future<bool> deleteAsync(int id) => isar.updates.delete(id);

  // Escape hatch for update-rooted transactions too specific to name.
  Future<T> transaction<T>(FutureOr<T> Function() body) =>
      dbWriteQueue.run(body);

  // Same, but opens the write transaction too, so callers never touch isar.
  Future<T> writeTransaction<T>(T Function() body) =>
      dbWriteQueue.run(() => isar.writeTxnSync(body));

  Future<T> writeTransactionAsync<T>(Future<T> Function() body) =>
      dbWriteQueue.run(() => isar.writeTxn(body));
}

final updateRepository = UpdateRepository();

// GLITCH
typedef UpdateDataGlitch = ({
  List<Update> entries,
  Map<int, Chapter> chapters,
  Map<int, Manga> mangas,
});

Future<UpdateDataGlitch> readUpdateData((ItemType, String) key) async {
      final db = isar;
      final ids = await db.mangas
          .filter()
          .itemTypeEqualTo(key.$1)
          .nameContains(key.$2, caseSensitive: false)
          .idProperty()
          .findAll();
      if (ids.isEmpty) return (entries: <Update>[], chapters: <int, Chapter>{}, mangas: <int, Manga>{});
      final entries = await db.updates
          .filter()
          .anyOf(ids, (q, int id) => q.mangaIdEqualTo(id))
          .findAll();
      return resolveUpdateDataGlitch(db, entries);

}

List<Stream<void>> watchUpdateChanges() => [
  isar.updates.watchLazy(),
  isar.mangas.watchLazy(),
  isar.chapters.watchLazy(),
];

Future<UpdateDataGlitch> resolveUpdateDataGlitch(
  Isar db,
  List<Update> entries,
) => db.txn(() async {
  final chapters = <int, Chapter>{};
  for (final e in entries) {
    if (!e.chapter.isLoaded) await e.chapter.load();
    final c = e.chapter.value;
    if (c != null) chapters[e.id!] = c;
  }
  final mangas = <int, Manga>{};
  for (final m in await db.mangas.getAll(
    chapters.values.map((c) => c.mangaId).whereType<int>().toSet().toList(),
  )) {
    if (m != null) mangas[m.id!] = m;
  }
  return (
    entries: entries
        .where((e) => mangas.containsKey(chapters[e.id]?.mangaId))
        .toList(),
    chapters: chapters,
    mangas: mangas,
  );
});
