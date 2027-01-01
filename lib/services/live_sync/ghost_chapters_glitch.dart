import 'dart:convert';

import 'package:isar_community/isar.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/history.dart';
import 'package:mangayomi/services/live_sync/codec_glitch.dart';
import 'package:mangayomi/repositories/live_sync_journal_glitch.dart';

bool isGhostChapterGlitch(LiveSyncJournalGlitch journal, Chapter chapter) {
  if ((chapter.name ?? '').isNotEmpty ||
      (chapter.archivePath ?? '').isNotEmpty) {
    return false;
  }
  final remote = journal.getSync('remote', 'chapter/${chapter.id}');
  if (remote == null) return false;
  final state = liveSyncMapGlitch(jsonDecode(remote.data));
  return !liveSyncMapGlitch(state['fields']).containsKey('metadata');
}

int removeGhostChaptersGlitch(LiveSyncJournalGlitch journal) {
  final db = journal.db;
  var removed = 0;
  for (final chapter in db.chapters.filter().nameEqualTo('').findAllSync()) {
    if (!isGhostChapterGlitch(journal, chapter)) continue;
    journal.captureSync(chapter, deleted: true);
    db.chapters.deleteSync(chapter.id!);
    for (final history
        in db.historys.where().chapterIdEqualTo(chapter.id).findAllSync()) {
      journal.captureSync(history, deleted: true);
      db.historys.deleteSync(history.id!);
    }
    removed++;
  }
  return removed;
}
