import 'package:mangayomi/glitch/eval/mihon/jellyfin_origin_glitch.dart'; // GLITCH

import 'dart:async';

import 'package:isar_community/isar.dart';
import 'package:mangayomi/eval/model/source_preference.dart';
import 'package:mangayomi/repositories/changed_part_repository.dart';
import 'package:mangayomi/repositories/db.dart';
import 'package:mangayomi/models/changed.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/repositories/db_write_queue.dart';

class SourceRepository {
  Source? getById(int id) => isar.sources.getSync(id);

  List<Source> getAll() => isar.sources.filter().idIsNotNull().findAllSync();

  Future<Source?> findByIdAsync(int id) => isar.sources.get(id);

  Future<List<Source>> getNonLocalByItemType(ItemType itemType) => isar.sources
      .filter()
      .idIsNotNull()
      .itemTypeEqualTo(itemType)
      .and()
      .isLocalEqualTo(false)
      .findAll();

  Source? findWithCodeByNameAndLang(
    String name,
    String lang, {
    bool installedOnly = false,
  }) {
    var found = isar.sources
        .filter()
        .nameEqualTo(name, caseSensitive: false)
        .langEqualTo(lang)
        .sourceCodeIsNotNull();
    if (installedOnly) {
      found = found.isActiveEqualTo(true).isAddedEqualTo(true);
    }
    return found.findFirstSync();
  }

  Source? findByNameAndLang(String? name, String? lang) =>
      isar.sources.filter().nameEqualTo(name).langEqualTo(lang).findFirstSync();

  List<Source> getInstalledByItemType(ItemType itemType) => isar.sources
      .filter()
      .isAddedEqualTo(true)
      .itemTypeEqualTo(itemType)
      .findAllSync();

  // Use composite index (itemType, isAdded) via where() for an index scan,
  // then narrow to isActive=true with a secondary filter on the small result set.
  Stream<List<Source>> watchAddedAndActiveByItemType(ItemType itemType) => isar
      .sources
      .where()
      .itemTypeIsAddedEqualTo(itemType, true)
      .filter()
      .isActiveEqualTo(true)
      .watch(fireImmediately: true);

  Stream<List<Source>> watchWithCodeByItemType(ItemType itemType) => isar
      .sources
      .filter()
      .sourceCodeIsNotEmpty()
      .and()
      .itemTypeEqualTo(itemType)
      .watch(fireImmediately: true);

  bool isNotEmptyActiveByItemTypeLangName(
    ItemType itemType,
    String lang,
    String name,
  ) => isar.sources
      .where()
      .itemTypeIsAddedEqualTo(itemType, true)
      .filter()
      .langContains(lang, caseSensitive: false)
      .and()
      .nameContains(name, caseSensitive: false)
      .and()
      .isActiveEqualTo(true)
      .isNotEmptySync();

  List<Source> getActiveByItemTypeLangName(
    ItemType itemType,
    String lang,
    String name,
  ) => isar.sources
      .where()
      .itemTypeIsAddedEqualTo(itemType, true)
      .filter()
      .langContains(lang, caseSensitive: false)
      .and()
      .nameContains(name, caseSensitive: false)
      .and()
      .isActiveEqualTo(true)
      .findAllSync();

  Stream<List<Source>> watchActiveByItemTypeLangName(
    ItemType itemType,
    String lang,
    String name,
  ) => isar.sources
      .where()
      .itemTypeIsAddedEqualTo(itemType, true)
      .filter()
      .langContains(lang, caseSensitive: false)
      .and()
      .nameContains(name, caseSensitive: false)
      .and()
      .isActiveEqualTo(true)
      .watch(fireImmediately: true);

  Stream<List<Source>> watchActiveExcludingHiddenItemTypes({
    required bool hideManga,
    required bool hideAnime,
    required bool hideNovel,
  }) => isar.sources
      .where()
      .isActiveEqualTo(true)
      .filter()
      .isAddedEqualTo(true)
      .optional(hideManga, (q) => q.not().itemTypeEqualTo(ItemType.manga))
      .optional(hideAnime, (q) => q.not().itemTypeEqualTo(ItemType.anime))
      .optional(hideNovel, (q) => q.not().itemTypeEqualTo(ItemType.novel))
      .watch(fireImmediately: true);

  List<Source> getPinnedByItemType(ItemType itemType) => isar.sources
      .filter()
      .isPinnedEqualTo(true)
      .and()
      .itemTypeEqualTo(itemType)
      .findAllSync();

  List<Source> getAddedByItemType(ItemType itemType) =>
      isar.sources.where().itemTypeIsAddedEqualTo(itemType, true).findAllSync();

  List<Id> getOrphanedLocalIds() => isar.sources
      .filter()
      .idIsNotNull()
      .isLocalEqualTo(true)
      .isAddedEqualTo(false)
      .idProperty()
      .findAllSync();

  List<Source> getByItemType(ItemType itemType) =>
      isar.sources.filter().itemTypeEqualTo(itemType).findAllSync();

  Stream<List<Source>> watchByItemType(ItemType itemType) => isar.sources
      .filter()
      .itemTypeEqualTo(itemType)
      .watch(fireImmediately: true);

  Stream<List<Source>> watchActiveByItemType(ItemType itemType) => isar.sources
      .where()
      .isActiveEqualTo(true)
      .filter()
      .itemTypeEqualTo(itemType)
      .watch(fireImmediately: true);

  // where().isActiveEqualTo() uses the isActive index for an efficient primary
  // scan; itemType and repo-visibility are secondary filters on the smaller set.
  // GLITCH
  Stream<List<Source>> watchActiveVisibleByItemType(ItemType itemType) => isar
      .sources
      .where()
      .isActiveEqualTo(true)
      .filter()
      .group(
        (q) => q.itemTypeEqualTo(itemType).or().unclassifiedGlitchEqualTo(true),
      )
      .watch(fireImmediately: true);

  // Stamps updatedAt for callers that just want to persist a mutated Source
  // they already hold, without setting the timestamp themselves.
  Future<void> save(Source source, {bool Function()? allowedGlitch}) =>
      dbWriteQueue.run(() {
        // GLITCH
        if (allowedGlitch?.call() == false) return;
        isar.writeTxnSync(() {
          source.updatedAt = DateTime.now().millisecondsSinceEpoch;
          isar.sources.putSync(
            preserveJellyfinApprovalGlitch(source),
          ); // GLITCH
        });
      });

  Future<void> delete(int id) =>
      dbWriteQueue.run(() => isar.writeTxn(() => isar.sources.delete(id)));

  Future<void> clearAll() =>
      dbWriteQueue.run(() => isar.writeTxnSync(() => isar.sources.clearSync()));

  // Sync primitive below is for callers already inside a write transaction
  // opened by another repository's transaction()/writeTransaction() (e.g.
  // restoreRepository) — it doesn't queue on its own.
  void putAllSync(List<Source> sources) => isar.sources.putAllSync(
    sources.map(preserveJellyfinApprovalGlitch).toList(),
  ); // GLITCH

  void clearSync() => isar.sources.clearSync();

  // Marks source as the last one tapped into within itemType, so it sorts
  // first next time; every other source of that itemType loses the flag.
  Future<void> markLastUsed(ItemType itemType, int? sourceId) =>
      dbWriteQueue.run(
        () => isar.writeTxn(() async {
          final rows = await isar.sources
              .filter()
              .itemTypeEqualTo(itemType)
              .group((q) => q.lastUsedEqualTo(true).or().idEqualTo(sourceId))
              .findAll();
          final changed = [
            for (final src in rows)
              if ((src.lastUsed ?? false) != (src.id == sourceId)) src,
          ];
          if (changed.isEmpty) return;
          final now = DateTime.now().millisecondsSinceEpoch;
          for (final src in changed) {
            src
              ..lastUsed = src.id == sourceId
              ..updatedAt = now;
          }
          await isar.sources.putAll(changed);
        }),
      );

  Future<void> putAll(List<Source> sources) => dbWriteQueue.run(
    () => isar.writeTxnSync(() => putAllSync(sources)), // GLITCH
  );

  Future<void> deleteAll(List<int> ids) =>
      dbWriteQueue.run(() => isar.writeTxn(() => isar.sources.deleteAll(ids)));

  // Obsolete/local sources have nothing to reinstall from, so they're fully
  // deleted; everything else just gets its code/flags cleared so it drops
  // back to "not installed" without losing its browse-list entry. Either way
  // its preferences (both value tables) are wiped, since they're meaningless
  // once the source is gone or has no code to read them.
  Future<void> uninstall(Source source) => dbWriteQueue.run(() {
    final sourcePrefsIds = isar.sourcePreferences
        .filter()
        .sourceIdEqualTo(source.id!)
        .idProperty()
        .findAllSync();
    final sourcePrefsStringIds = isar.sourcePreferenceStringValues
        .filter()
        .sourceIdEqualTo(source.id!)
        .idProperty()
        .findAllSync();
    isar.writeTxnSync(() {
      if ((source.isObsolete ?? false) || (source.isLocal ?? false)) {
        isar.sources.deleteSync(source.id!);
        changedPartRepository.recordIfSyncOn(
          ActionType.removeExtension,
          source.id,
          "{}",
          false,
        );
      } else {
        isar.sources.putSync(
          source
            ..sourceCode = ""
            ..isAdded = false
            ..isPinned = false
            ..versionLast = source.version
            ..updatedAt = DateTime.now().millisecondsSinceEpoch,
        );
      }
      isar.sourcePreferences.deleteAllSync(sourcePrefsIds);
      isar.sourcePreferenceStringValues.deleteAllSync(sourcePrefsStringIds);
    });
  });

  // Escape hatch for source-rooted transactions too specific to name.
  Future<T> transaction<T>(FutureOr<T> Function() body) =>
      dbWriteQueue.run(body);
}

final sourceRepository = SourceRepository();
