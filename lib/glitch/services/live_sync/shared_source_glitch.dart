import 'package:isar_community/isar.dart';
import 'package:mangayomi/glitch/eval/mihon/source_glitch.dart';
import 'package:mangayomi/glitch/repositories/live_sync_journal_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/apply_glitch.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/source.dart';

var _changedGlitch = true;

void liveSyncSharedSourcesChangedGlitch() => _changedGlitch = true;

bool liveSyncSharedSourcesDueGlitch() {
  final due = _changedGlitch;
  _changedGlitch = false;
  return due;
}

void liveSyncRelinkSharedSourcesGlitch(LiveSyncJournalGlitch journal) {
  final db = journal.db;
  final used = db.mangas.where().sourceIdProperty().findAllSync().toSet();
  for (final id in used.whereType<int>()) {
    final source = db.sources.getSync(id);
    if (source == null ||
        sharedSourceIdsGlitch(db.sources.getSync, id).length < 2) {
      continue;
    }
    for (final work
        in db.mangas
            .filter()
            .sourceIdEqualTo(id)
            .not()
            .itemTypeEqualTo(source.itemType)
            .findAllSync()) {
      final own = db.sources.getSync(
        localSourceIdGlitch(db.sources.getSync, id, work.itemType),
      );
      if (own == null || own.id == id || own.itemType != work.itemType) {
        continue;
      }
      db.mangas.putSync(work..sourceId = own.id);
      LiveSyncApplyGlitch(journal)
        ..remember(own)
        ..remember(work);
    }
  }
}
