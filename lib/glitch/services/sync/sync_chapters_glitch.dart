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
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:mangayomi/utils/client_id.dart';

void _rememberAlias(int clientId, Chapter chapter) {
  if (clientId == chapter.clientId) return;
  isar.syncChapterAliasGlitchs.putSync(
    SyncChapterAliasGlitch(id: clientId, chapterClientId: chapter.clientId!),
  );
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
    _rememberAlias(drop.clientId!, keep);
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
