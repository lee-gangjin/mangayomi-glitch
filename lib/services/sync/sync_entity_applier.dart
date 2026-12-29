import 'package:mangayomi/glitch/services/sync/sync_worker_glitch.dart'; // GLITCH
import 'package:mangayomi/glitch/services/extension_repositories_glitch.dart'; // GLITCH

import 'dart:async';

import 'package:isar_community/isar.dart';
import 'package:mangayomi/repositories/db.dart';
import 'package:mangayomi/models/category.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/history.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/glitch/models/sync_chapter_alias_glitch.dart';
import 'package:mangayomi/models/track.dart';
import 'package:mangayomi/models/update.dart';
import 'package:mangayomi/repositories/db_write_queue.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:mangayomi/services/sync/sync_wire_types.dart';
import 'package:mangayomi/glitch/services/sync/sync_chapters_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/title_settings_glitch.dart';

class SyncEntityApplier {
  const SyncEntityApplier({this.rowsPerTransaction = 250})
    : assert(rowsPerTransaction > 0);

  final int rowsPerTransaction;

  Future<bool> apply(Map<String, dynamic> response) =>
      GlitchSyncWorker.active?.apply(response) ?? applyLocallyGlitch(response);

  Future<bool> applyLocallyGlitch(Map<String, dynamic> response) async {
    final lookups = _Lookups();
    var settingsChanged = false;

    final steps = <void Function()>[];

    final mangaRemap = (response['mangaClientIdRemap'] as Map?)?.map(
      (k, v) => MapEntry(int.parse(k as String), v as int),
    );
    final chapterRemap = (response['chapterClientIdRemap'] as Map?)?.map(
      (k, v) => MapEntry(int.parse(k as String), v as int),
    );
    if (mangaRemap != null) {
      for (final e in mangaRemap.entries) {
        steps.add(() => _remapManga(lookups, e.key, e.value));
      }
    }
    if (chapterRemap != null) {
      for (final e in chapterRemap.entries) {
        steps.add(() => _remapChapter(lookups, e.key, e.value));
      }
    }
    for (final row in _rows(response['categories'])) {
      steps.add(() => _applyCategory(lookups, row));
    }
    for (final row in _rows(response['manga'])) {
      steps.add(() => _applyManga(lookups, row));
    }
    for (final row in _rows(response['chapters'])) {
      steps.add(() => _applyChapter(lookups, row));
    }
    for (final row in _rows(response['tracks'])) {
      steps.add(() => _applyTrack(lookups, row));
    }
    for (final row in _rows(response['histories'])) {
      steps.add(() => _applyHistory(lookups, row));
    }
    for (final row in _rows(response['updates'])) {
      steps.add(() => _applyUpdate(lookups, row));
    }
    final settingsWire = response['settings'] as Map<String, dynamic>?;
    if (settingsWire != null) {
      steps.add(() => settingsChanged = _applySettings(settingsWire));
    }
    final tombstones = response['tombstones'] as Map<String, dynamic>?;
    if (tombstones != null) {
      steps.add(() => _applyTombstones(lookups, tombstones));
    }

    if (steps.isEmpty) return false;

    for (var start = 0; start < steps.length; start += rowsPerTransaction) {
      final end = start + rowsPerTransaction < steps.length
          ? start + rowsPerTransaction
          : steps.length;
      await dbWriteQueue.run(() {
        isar.writeTxnSync(() {
          for (var i = start; i < end; i++) {
            steps[i]();
          }
        });
      });
      if (end < steps.length) {
        await Future<void>.delayed(Duration.zero);
      }
    }
    return settingsChanged;
  }

  static Iterable<Map<String, dynamic>> _rows(Object? list) =>
      (list as List? ?? const []).cast<Map<String, dynamic>>();

  void _remapManga(_Lookups l, int from, int to) {
    final manga = l.manga(from);
    if (manga == null) return;
    manga.clientId = to;
    isar.mangas.putSync(manga);
    l.rememberManga(manga, forgetClientId: from);
  }

  void _remapChapter(_Lookups l, int from, int to) {
    var chapter = l.chapter(from);
    if (chapter == null) return;
    final target = l.chapter(to);
    if (chapter.clientId != from &&
        isar.syncChapterAliasGlitchs.getSync(from) != null) {
      if (target != null && target.id != chapter.id) {
        mergeSyncChaptersGlitch(chapter, target);
      }
      rememberSyncChapterAliasGlitch(to, chapter);
      return;
    }
    if (target != null && target.id != chapter.id) {
      mergeSyncChaptersGlitch(target, chapter);
      chapter = target;
    }
    chapter.clientId = to;
    isar.chapters.putSync(chapter);
    for (final alias
        in isar.syncChapterAliasGlitchs
            .where()
            .chapterClientIdEqualTo(from)
            .findAllSync()) {
      alias.chapterClientId = to;
      isar.syncChapterAliasGlitchs.putSync(alias);
    }
    isar.syncChapterAliasGlitchs.deleteSync(to);
    rememberSyncChapterAliasGlitch(from, chapter);
  }

  void _applyCategory(_Lookups l, Map<String, dynamic> wire) {
    final incoming = wire['updatedAt'] as int;
    final clientId = wire['clientId'] as int;
    final existing = l.category(clientId);
    if (existing != null && (existing.updatedAt ?? 0) >= incoming) return;
    final category =
        existing ?? Category(name: '', forItemType: ItemType.manga);
    category
      ..clientId = clientId
      ..name = wire['name'] as String
      ..forItemType = itemTypeFromWire(wire['forItemType'] as String)
      ..pos = wire['pos'] as int?
      ..hide = wire['hide'] as bool?
      ..shouldUpdate = wire['shouldUpdate'] as bool?
      ..updatedAt = incoming;
    isar.categorys.putSync(category);
    l.rememberCategory(category);
  }

  void _applyManga(_Lookups l, Map<String, dynamic> wire) {
    final incoming = wire['updatedAt'] as int;
    final clientId = wire['clientId'] as int;
    final itemType = itemTypeFromWire(wire['itemType'] as String);
    var existing = l.manga(clientId);
    existing ??= _mangaByLinkAndItemType(
      (wire['link'] as String?) ?? '',
      itemType,
    );
    if (existing != null && (existing.updatedAt ?? 0) >= incoming) {
      l.rememberManga(existing);
      return;
    }

    final categoryClientIds = (wire['categoryClientIds'] as List?)?.cast<int>();
    final localCategoryIds = categoryClientIds
        ?.map((id) => l.category(id)?.id)
        .nonNulls
        .toList();

    final manga =
        existing ??
        Manga(
          source: null,
          author: null,
          artist: null,
          genre: null,
          imageUrl: null,
          lang: null,
          link: null,
          name: null,
          status: Status.unknown,
          description: null,
          sourceId: null,
        );
    manga
      ..clientId = clientId
      ..source = wire['source'] as String?
      ..sourceId = wire['sourceId'] as int?
      ..link = wire['link'] as String?
      ..itemType = itemType
      ..name = wire['name'] as String?
      ..imageUrl = wire['imageUrl'] as String?
      ..description = wire['description'] as String?
      ..author = wire['author'] as String?
      ..artist = wire['artist'] as String?
      ..status = statusFromWire(wire['status'] as String?)
      ..genre = (wire['genre'] as List?)?.cast<String>()
      ..lang = wire['lang'] as String?
      ..lastUpdate = wire['lastUpdate'] as int?
      ..favorite = wire['favorite'] as bool?
      ..dateAdded = wire['dateAdded'] as int?
      ..lastRead = wire['lastRead'] as int?
      ..isLocalArchive = wire['isLocalArchive'] as bool?
      ..customCoverFromTracker = wire['customCoverFromTracker'] as String?
      ..smartUpdateDays = wire['smartUpdateDays'] as int?
      ..updatedAt = incoming;
    if (localCategoryIds != null) manga.categories = localCategoryIds;
    isar.mangas.putSync(manga);
    l.rememberManga(manga);
  }

  void _applyChapter(_Lookups l, Map<String, dynamic> wire) {
    final incoming = wire['updatedAt'] as int;
    final clientId = wire['clientId'] as int;
    final mangaLocal = l.manga(wire['mangaClientId'] as int);
    if (mangaLocal == null) return;

    final index = l.chapters(mangaLocal);
    final candidate = Chapter(
      mangaId: mangaLocal.id,
      name: wire['name'] as String?,
      url: wire['url'] as String?,
      scanlator: wire['scanlator'] as String?,
    );
    var existing = l.chapter(clientId);
    if (existing?.mangaId != mangaLocal.id) existing = null;
    existing ??= index.find(candidate);
    final alias = existing?.clientId != null && existing!.clientId != clientId;
    if (existing != null) {
      if (existing.clientId == null) {
        existing.clientId = clientId;
        isar.chapters.putSync(existing);
      } else {
        rememberSyncChapterAliasGlitch(clientId, existing);
      }
      index.remember(candidate, id: existing.id);
    }
    if (existing != null && (existing.updatedAt ?? 0) >= incoming) {
      return;
    }

    final chapter =
        existing ??
        Chapter(mangaId: mangaLocal.id, name: wire['name'] as String?);
    chapter
      ..clientId = existing?.clientId ?? clientId
      ..mangaId = mangaLocal.id
      ..name = alias ? existing.name : wire['name'] as String?
      ..url = alias ? existing.url : wire['url'] as String?
      ..scanlator = alias ? existing.scanlator : wire['scanlator'] as String?
      ..dateUpload = (wire['dateUpload'] as int?)?.toString() ?? ''
      ..isFiller = wire['isFiller'] as bool?
      ..thumbnailUrl = wire['thumbnailUrl'] as String?
      ..description = wire['description'] as String?
      ..downloadSize = (wire['downloadSize'] as int?)?.toString()
      ..duration = (wire['duration'] as int?)?.toString()
      ..isRead = wire['isRead'] as bool?
      ..isBookmarked = wire['isBookmarked'] as bool?
      ..lastPageRead = wire['lastPageRead'] as String?
      ..manga.value = mangaLocal
      ..updatedAt = incoming;
    isar.chapters.putSync(chapter);
    chapter.manga.saveSync();
    index.remember(chapter);
  }

  void _applyTrack(_Lookups l, Map<String, dynamic> wire) {
    final incoming = wire['updatedAt'] as int;
    final clientId = wire['clientId'] as int;
    final mangaLocal = l.manga(wire['mangaClientId'] as int);
    if (mangaLocal == null) return;

    var existing = _trackByClientId(clientId);
    existing ??= _trackBySyncIdAndMangaId(
      wire['syncId'] as int?,
      mangaLocal.id!,
    );
    if (existing != null && (existing.updatedAt ?? 0) >= incoming) return;

    final track =
        existing ??
        Track(status: trackStatusFromWire(wire['status'] as String?));
    track
      ..clientId = clientId
      ..mangaId = mangaLocal.id
      ..syncId = wire['syncId'] as int?
      ..mediaId = wire['mediaId'] as int?
      ..libraryId = wire['libraryId'] as int?
      ..title = wire['title'] as String?
      ..lastChapterRead = wire['lastChapterRead'] as int?
      ..totalChapter = wire['totalChapter'] as int?
      ..score = wire['score'] as int?
      ..status = trackStatusFromWire(wire['status'] as String?)
      ..startedReadingDate = wire['startedReadingDate'] as int?
      ..finishedReadingDate = wire['finishedReadingDate'] as int?
      ..trackingUrl = wire['trackingUrl'] as String?
      ..itemType = itemTypeFromWire(wire['itemType'] as String)
      ..updatedAt = incoming;
    isar.tracks.putSync(track);
  }

  void _applyHistory(_Lookups l, Map<String, dynamic> wire) {
    final incoming = wire['updatedAt'] as int;
    final clientId = wire['clientId'] as int;
    final mangaLocal = l.manga(wire['mangaClientId'] as int);
    final chapterLocal = l.chapter(wire['chapterClientId'] as int);
    if (mangaLocal == null || chapterLocal == null) return;

    var existing = _historyByClientId(clientId);
    existing ??= isar.historys
        .where()
        .chapterIdEqualTo(chapterLocal.id)
        .findFirstSync();
    if (existing != null && (existing.updatedAt ?? 0) >= incoming) return;

    final history =
        existing ??
        History(
          itemType: itemTypeFromWire(wire['itemType'] as String),
          chapterId: chapterLocal.id,
          mangaId: mangaLocal.id,
          date: null,
        );
    history
      ..clientId = clientId
      ..mangaId = mangaLocal.id
      ..chapterId = chapterLocal.id
      ..itemType = itemTypeFromWire(wire['itemType'] as String)
      ..date = (wire['date'] as int?)?.toString() ?? ''
      ..readingTimeSeconds = wire['readingTimeSeconds'] as int?
      ..chapter.value = chapterLocal
      ..updatedAt = incoming;
    isar.historys.putSync(history);
    history.chapter.saveSync();
  }

  void _applyUpdate(_Lookups l, Map<String, dynamic> wire) {
    final incoming = wire['updatedAt'] as int;
    final clientId = wire['clientId'] as int;
    final mangaLocal = l.manga(wire['mangaClientId'] as int);
    if (mangaLocal == null) return;

    var existing = _updateByClientId(clientId);
    existing ??= isar.updates
        .where()
        .mangaIdEqualTo(mangaLocal.id)
        .filter()
        .chapterNameEqualTo(wire['chapterName'] as String?)
        .findFirstSync();
    if (existing != null && (existing.updatedAt ?? 0) >= incoming) return;

    final update =
        existing ??
        Update(
          mangaId: mangaLocal.id,
          chapterName: wire['chapterName'] as String?,
          date: null,
        );
    update
      ..clientId = clientId
      ..mangaId = mangaLocal.id
      ..chapterName = wire['chapterName'] as String?
      ..date = (wire['date'] as int?)?.toString() ?? ''
      ..updatedAt = incoming;
    final chapterName = wire['chapterName'] as String?;
    final chapterLocal = (chapterName == null || chapterName.isEmpty)
        ? null
        : _chapterByNameAndMangaId(chapterName, mangaLocal.id!);
    if (chapterLocal == null) {
      isar.updates.putSync(update);
    } else {
      isar.updates.putSync(update..chapter.value = chapterLocal);
      update.chapter.saveSync();
    }
  }

  bool _applySettings(Map<String, dynamic> wire) {
    final incomingUpdatedAt = wire['updatedAt'] as int;
    final oldSettings = settingsRepository.current;
    if ((oldSettings.updatedAt ?? 0) >= incomingUpdatedAt) return false;
    final data = Map<String, dynamic>.from(wire['data'] as Map);
    data['updatedAt'] = incomingUpdatedAt;
    final settings = Settings.fromJson(data)
      ..id = oldSettings.id
      ..localFolders = oldSettings.localFolders
      ..namedLocalFolders = oldSettings.namedLocalFolders
      ..downloadLocalFolderName = oldSettings.downloadLocalFolderName
      ..askDownloadDestination = oldSettings.askDownloadDestination
      ..androidProxyServer = oldSettings.androidProxyServer
      ..jrePath = oldSettings.jrePath
      ..extensionServerPath = oldSettings.extensionServerPath
      ..updatesLastSeenAt = oldSettings.updatesLastSeenAt
      ..libraryLastCategoryIdMangas = oldSettings.libraryLastCategoryIdMangas
      ..libraryLastCategoryIdAnime = oldSettings.libraryLastCategoryIdAnime
      ..libraryLastCategoryIdNovel = oldSettings.libraryLastCategoryIdNovel
      ..cookiesList = oldSettings.cookiesList;
    keepPrivateRepositoriesGlitch(settings, oldSettings); // GLITCH
    settingsRepository.putSyncIn(isar, settings);
    return true;
  }

  void _applyTombstones(_Lookups l, Map<String, dynamic> tombstones) {
    for (final clientId in (tombstones['categories'] as List? ?? [])) {
      final row = l.category(clientId as int);
      if (row != null) {
        isar.categorys.deleteSync(row.id!);
        l.forgetCategory(clientId);
      }
    }
    for (final clientId in (tombstones['manga'] as List? ?? [])) {
      final row = l.manga(clientId as int);
      if (row != null) {
        isar.mangas.deleteSync(row.id!);
        unawaited(wipeTitleSettingsGlitch(row.id!).catchError((_) {}));
        l.forgetManga(clientId);
      }
    }
    for (final clientId in (tombstones['chapters'] as List? ?? [])) {
      if (isar.syncChapterAliasGlitchs.deleteSync(clientId as int)) continue;
      final row = l.chapter(clientId);
      if (row != null) {
        isar.chapters.deleteSync(row.id!);
        if (row.clientId != null) {
          isar.syncChapterAliasGlitchs
              .where()
              .chapterClientIdEqualTo(row.clientId!)
              .deleteAllSync();
        }
      }
    }
    for (final clientId in (tombstones['tracks'] as List? ?? [])) {
      final row = _trackByClientId(clientId as int);
      if (row != null) isar.tracks.deleteSync(row.id!);
    }
    for (final clientId in (tombstones['histories'] as List? ?? [])) {
      final row = _historyByClientId(clientId as int);
      if (row != null) isar.historys.deleteSync(row.id!);
    }
    for (final clientId in (tombstones['updates'] as List? ?? [])) {
      final row = _updateByClientId(clientId as int);
      if (row != null) isar.updates.deleteSync(row.id!);
    }
  }

  static Manga? _mangaByLinkAndItemType(String link, ItemType itemType) => isar
      .mangas
      .where()
      .itemTypeEqualTo(itemType)
      .filter()
      .linkEqualTo(link)
      .findFirstSync();

  static Chapter? _chapterByNameAndMangaId(String name, int mangaId) => isar
      .chapters
      .where()
      .mangaIdEqualToAnyIsRead(mangaId)
      .filter()
      .nameEqualTo(name)
      .findFirstSync();

  static Track? _trackByClientId(int clientId) =>
      isar.tracks.where().clientIdEqualTo(clientId).findFirstSync() ??
      isar.tracks.getSync(clientId);

  static Track? _trackBySyncIdAndMangaId(int? syncId, int mangaId) => isar
      .tracks
      .where()
      .mangaIdEqualToAnyItemType(mangaId)
      .filter()
      .syncIdEqualTo(syncId)
      .findFirstSync();

  static History? _historyByClientId(int clientId) =>
      isar.historys.where().clientIdEqualTo(clientId).findFirstSync() ??
      isar.historys.getSync(clientId);

  static Update? _updateByClientId(int clientId) =>
      isar.updates.where().clientIdEqualTo(clientId).findFirstSync() ??
      isar.updates.getSync(clientId);
}

class _Lookups {
  final Map<int, Manga?> _manga = {};
  final Map<int, SyncChapterIndexGlitch> _chapters = {};
  final Map<int, Category?> _category = {};

  Manga? manga(int clientId) {
    if (_manga.containsKey(clientId)) return _manga[clientId];
    final row =
        isar.mangas.where().clientIdEqualTo(clientId).findFirstSync() ??
        isar.mangas.getSync(clientId);
    _manga[clientId] = row;
    return row;
  }

  Chapter? chapter(int clientId) => syncChapterByClientIdGlitch(clientId);

  SyncChapterIndexGlitch chapters(Manga manga) =>
      _chapters.putIfAbsent(manga.id!, () => SyncChapterIndexGlitch(manga));

  Category? category(int clientId) {
    if (_category.containsKey(clientId)) return _category[clientId];
    final row =
        isar.categorys.where().clientIdEqualTo(clientId).findFirstSync() ??
        isar.categorys.getSync(clientId);
    _category[clientId] = row;
    return row;
  }

  void rememberManga(Manga m, {int? forgetClientId}) {
    if (forgetClientId != null) _manga.remove(forgetClientId);
    if (m.clientId != null) _manga[m.clientId!] = m;
  }

  void rememberCategory(Category c) {
    if (c.clientId != null) _category[c.clientId!] = c;
  }

  void forgetManga(int clientId) => _manga[clientId] = null;
  void forgetCategory(int clientId) => _category[clientId] = null;
}
