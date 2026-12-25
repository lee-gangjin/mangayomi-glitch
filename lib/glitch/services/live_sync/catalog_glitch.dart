import 'dart:convert';

import 'package:isar_community/isar.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/download.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/glitch/models/live_sync_record_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/apply_glitch.dart';
import 'package:mangayomi/glitch/repositories/live_sync_journal_glitch.dart';
import 'package:mangayomi/glitch/services/sync/sync_chapters_glitch.dart';

List<Chapter> liveSyncBrokenLinksGlitch(LiveSyncJournalGlitch journal) {
  final ids = journal.records
      .where()
      .scopeKindEqualTo(journal.scope, 'server')
      .entityProperty()
      .findAllSync()
      .where((e) => e.startsWith('chapter/'))
      .map((e) => int.tryParse(e.split('/').last))
      .whereType<int>()
      .toSet();
  return journal.db.chapters
      .getAllSync(ids.toList())
      .whereType<Chapter>()
      .where(
        (c) =>
            c.mangaId != c.manga.value?.id &&
            journal.db.mangas.getSync(c.mangaId ?? -1) != null,
      )
      .toList();
}

void repairLiveSyncCatalogGlitch(LiveSyncJournalGlitch journal) {
  final db = journal.db;
  final replacements = <String, String>{};
  for (final broken in liveSyncBrokenLinksGlitch(journal)) {
    final chapter = db.chapters.getSync(broken.id!);
    if (chapter == null) continue;
    final parent = db.mangas.getSync(chapter.mangaId!)!;
    final copies = db.chapters
        .where()
        .mangaIdEqualToAnyIsRead(parent.id)
        .filter()
        .urlEqualTo(chapter.url)
        .findAllSync();
    if (copies.any(
      (c) => journal.records
          .where()
          .entityEqualTo('chapter/${c.id}')
          .filter()
          .scopeEqualTo(journal.scope)
          .kindEqualTo('outbox')
          .isNotEmptySync(),
    )) {
      chapter.manga.value = parent;
      chapter.manga.saveSync();
      continue;
    }
    copies.sort((a, b) {
      final downloadedA = db.downloads.getSync(a.id!) != null;
      final downloadedB = db.downloads.getSync(b.id!) != null;
      if (downloadedA != downloadedB) return downloadedA ? -1 : 1;
      return (b.updatedAt ?? 0).compareTo(a.updatedAt ?? 0);
    });
    final keep = copies.first;
    for (final drop in copies.skip(1)) {
      final key = 'chapter/${drop.id}', target = 'chapter/${keep.id}';
      mergeSyncChaptersGlitch(keep, drop);
      replacements[key] = target;
      for (final row
          in journal.records.where().entityEqualTo(key).findAllSync()) {
        if (!['server', 'remote', 'apply'].contains(row.kind)) continue;
        final scoped = LiveSyncJournalGlitch(db, row.scope);
        final previous = scoped.getSync(row.kind, target);
        final state = jsonDecode(row.data) as Map;
        if (previous == null ||
            BigInt.parse(state['revision'] as String) >
                BigInt.parse(jsonDecode(previous.data)['revision'] as String)) {
          journal.records.putSync(scoped.row(row.kind, target, state));
        }
      }
    }
    keep.manga.value = parent;
    keep.manga.saveSync();
    LiveSyncApplyGlitch(journal).remember(keep);
    if (parent.itemType == ItemType.manga) {
      liveSyncReaderPageIndexGlitch(db, keep);
    }
    if (copies.length > 1) journal.captureSync(keep, force: true);
  }
  if (replacements.isEmpty) return;
  for (final row
      in journal.records
          .where()
          .scopeKindEqualTo(journal.scope, 'mapping')
          .findAllSync()) {
    final target = replacements[jsonDecode(row.data)];
    if (target == null) continue;
    row.data = jsonEncode(target);
    journal.records.putSync(row);
  }
}
