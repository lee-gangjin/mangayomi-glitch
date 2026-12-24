import 'dart:math';

import 'package:isar_community/isar.dart';
import 'package:mangayomi/repositories/db.dart';
import 'package:mangayomi/glitch/services/live_sync/apply_glitch.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/download.dart';
import 'package:mangayomi/models/history.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/glitch/models/sync_chapter_alias_glitch.dart';
import 'package:mangayomi/models/update.dart';
import 'package:mangayomi/repositories/db_write_queue.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:mangayomi/utils/chapter_recognition.dart';
import 'package:mangayomi/utils/client_id.dart';
import 'package:mangayomi/utils/extensions/string_extensions.dart';

Chapter? syncChapterByClientIdGlitch(int clientId) {
  final direct = isar.chapters
      .where()
      .clientIdEqualTo(clientId)
      .findFirstSync();
  if (direct != null) return direct;
  final alias = isar.syncChapterAliasGlitchs.getSync(clientId);
  if (alias != null) {
    return isar.chapters
        .where()
        .clientIdEqualTo(alias.chapterClientId)
        .findFirstSync();
  }
  final legacy = isar.chapters.getSync(clientId);
  return legacy?.clientId == null ? legacy : null;
}

void rememberSyncChapterAliasGlitch(int clientId, Chapter chapter) {
  chapter.clientId ??= generateClientId();
  if (clientId == chapter.clientId) return;
  isar.syncChapterAliasGlitchs.putSync(
    SyncChapterAliasGlitch(id: clientId, chapterClientId: chapter.clientId!),
  );
}

class SyncChapterIndexGlitch {
  SyncChapterIndexGlitch(this.manga) {
    final chapters = isar.chapters
        .where()
        .mangaIdEqualToAnyIsRead(manga.id)
        .findAllSync();
    final downloads = isar.downloads
        .getAllSync(chapters.map((c) => c.id!).toList())
        .nonNulls
        .toList();
    final downloadedIds = downloads.map((d) => d.id).toSet();
    final completeIds = downloads
        .where((d) => d.isDownload == true)
        .map((d) => d.id)
        .toSet();
    chapters.sort((a, b) {
      if (completeIds.contains(a.id) != completeIds.contains(b.id)) {
        return completeIds.contains(a.id) ? -1 : 1;
      }
      final aDownload = downloadedIds.contains(a.id);
      final bDownload = downloadedIds.contains(b.id);
      if (aDownload != bDownload) return aDownload ? -1 : 1;
      return (b.updatedAt ?? 0).compareTo(a.updatedAt ?? 0);
    });
    for (final chapter in chapters) {
      final existing = find(chapter);
      if (existing == null) {
        remember(chapter);
      } else {
        mergeSyncChaptersGlitch(existing, chapter);
        remember(chapter, id: existing.id);
        remember(existing);
      }
    }
  }

  final Manga manga;
  final _urls = <String, int>{};
  final _episodes = <(String, String), int>{};
  final _recognition = ChapterRecognition();

  String? _url(Chapter chapter) {
    final url = chapter.url?.trim();
    return url == null || url.isEmpty ? null : url.getUrlWithoutDomain;
  }

  (String, String)? _episode(Chapter chapter) {
    final name = chapter.name?.trim();
    if (name == null ||
        name.isEmpty ||
        (chapter.archivePath ?? '').isNotEmpty) {
      return null;
    }
    final identity = _recognition.chapterIdentityKey(
      manga.name ?? '',
      name,
      chapter.scanlator ?? '',
    );
    return identity == null ? null : (identity, name);
  }

  Chapter? find(Chapter chapter) {
    final id = _urls[_url(chapter)] ?? _episodes[_episode(chapter)];
    return id == null ? null : isar.chapters.getSync(id);
  }

  void remember(Chapter chapter, {int? id}) {
    final url = _url(chapter);
    final episode = _episode(chapter);
    if (url != null) _urls[url] = id ?? chapter.id!;
    if (episode != null) _episodes[episode] = id ?? chapter.id!;
  }
}

void mergeSyncChaptersGlitch(Chapter keep, Chapter drop) {
  if (keep.id == drop.id) return;
  keep.clientId ??= generateClientId();
  if (drop.clientId != null) {
    for (final alias
        in isar.syncChapterAliasGlitchs
            .where()
            .chapterClientIdEqualTo(drop.clientId!)
            .findAllSync()) {
      alias.chapterClientId = keep.clientId!;
      isar.syncChapterAliasGlitchs.putSync(alias);
    }
    rememberSyncChapterAliasGlitch(drop.clientId!, keep);
  }
  keep.isRead = (keep.isRead ?? false) || (drop.isRead ?? false);
  keep.isBookmarked =
      (keep.isBookmarked ?? false) || (drop.isBookmarked ?? false);
  final keepProgress = double.tryParse(keep.lastPageRead ?? '') ?? -1;
  final dropProgress = double.tryParse(drop.lastPageRead ?? '') ?? -1;
  if ((keep.lastPageRead ?? '').isEmpty || dropProgress > keepProgress) {
    keep.lastPageRead = drop.lastPageRead;
  }
  keep.updatedAt = max(
    DateTime.now().millisecondsSinceEpoch,
    max(keep.updatedAt ?? 0, drop.updatedAt ?? 0),
  );
  final download = isar.downloads.getSync(drop.id!);
  if (download != null) {
    final keptDownload = isar.downloads.getSync(keep.id!);
    if (keptDownload == null ||
        (download.isDownload == true && keptDownload.isDownload != true)) {
      keep
        ..name = drop.name
        ..scanlator = drop.scanlator;
      download
        ..id = keep.id
        ..chapter.value = keep;
      isar.downloads.putSync(download);
      download.chapter.saveSync();
    }
    isar.downloads.deleteSync(drop.id!);
  }
  isar.chapters.putSync(keep);
  for (final history
      in isar.historys.where().chapterIdEqualTo(drop.id).findAllSync()) {
    history
      ..chapterId = keep.id
      ..chapter.value = keep;
    isar.historys.putSync(history);
    history.chapter.saveSync();
  }
  for (final update
      in isar.updates
          .where()
          .mangaIdEqualTo(keep.mangaId)
          .filter()
          .chapter((q) => q.idEqualTo(drop.id))
          .findAllSync()) {
    update.chapter.value = keep;
    isar.updates.putSync(update);
    update.chapter.saveSync();
  }
  final page = int.tryParse(keep.lastPageRead ?? '');
  if (keep.isRead != true &&
      page != null &&
      page > 0 &&
      isar.mangas.getSync(keep.mangaId ?? -1)?.itemType == ItemType.manga) {
    liveSyncReaderPageIndexesGlitch(isar, {
      keep.id!: page - 1,
      drop.id!: 0,
    }, markUpdated: false);
  } else {
    final settings = isar.settings.getSync(227);
    final pages = settings?.chapterPageIndexList;
    if (pages != null && pages.any((p) => p.chapterId == drop.id)) {
      final kept = pages.where((p) => p.chapterId == keep.id).firstOrNull;
      settings!.chapterPageIndexList = [
        for (final page in pages)
          if (page.chapterId != drop.id)
            page
          else if (kept == null)
            ChapterPageIndex(chapterId: keep.id, index: page.index),
      ];
      settingsRepository.putSyncIn(isar, settings);
    }
  }
  isar.chapters.deleteSync(drop.id!);
}

Future<void> repairSyncChaptersGlitch() async {
  final ids = isar.mangas.where().idProperty().findAllSync();
  for (final id in ids) {
    await dbWriteQueue.run(
      () => isar.writeTxnSync(() {
        final manga = isar.mangas.getSync(id);
        if (manga != null && manga.isLocalArchive != true) {
          SyncChapterIndexGlitch(manga);
        }
      }),
    );
    await Future<void>.delayed(Duration.zero);
  }
}
