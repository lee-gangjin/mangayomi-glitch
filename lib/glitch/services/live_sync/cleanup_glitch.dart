import 'dart:convert';

import 'package:isar_community/isar.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/download.dart';
import 'package:mangayomi/models/history.dart';
import 'package:mangayomi/glitch/models/live_sync_record_glitch.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/glitch/services/live_sync/account_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/codec_glitch.dart';
import 'package:mangayomi/glitch/repositories/live_sync_journal_glitch.dart';

typedef LiveSyncCleanupPlanGlitch = ({
  List<Chapter> chapters,
  List<History> histories,
  List<LiveSyncRecordGlitch> staleRecords,
  int protectedDownloads,
});

class LiveSyncCleanupGlitch {
  LiveSyncCleanupGlitch(this.journal);
  final LiveSyncJournalGlitch journal;

  bool _protected(String key, {bool pendingOnly = false}) => journal.records
      .where()
      .entityEqualTo(key)
      .filter()
      .scopeEqualTo(journal.scope)
      .anyOf(
        pendingOnly ? ['outbox'] : ['server', 'remote', 'outbox'],
        (q, kind) => q.kindEqualTo(kind),
      )
      .isNotEmptySync();

  bool _resolvable(Chapter chapter) {
    final parent = journal.db.mangas.getSync(chapter.mangaId ?? -1);
    final saved = journal.getSync('local', 'work/${chapter.mangaId}');
    final raw = parent != null
        ? LiveSyncJournalGlitch.value(parent)
        : saved == null
        ? <String, dynamic>{}
        : liveSyncMapGlitch(jsonDecode(saved.data)['value']);
    if (raw.isEmpty) return false;
    final source = raw['sourceId'] as int?;
    if (source == null ||
        (journal.db.sources.getSync(source) == null &&
            journal.getSync('local', 'source/$source') == null)) {
      return false;
    }
    try {
      normalizeLiveSyncURLGlitch(
        raw['link'] as String? ?? '',
        lenient: journal.lenientIdentities,
      );
      normalizeLiveSyncURLGlitch(
        chapter.url ?? '',
        lenient: journal.lenientIdentities,
      );
      return true;
    } on LiveSyncErrorGlitch {
      return false;
    }
  }

  LiveSyncCleanupPlanGlitch preview() {
    final db = journal.db;
    final candidates = <int>{}, orphanHistory = <int>{};
    final staleRecords = <LiveSyncRecordGlitch>[];
    for (final kind in ['excluded', 'conflict']) {
      for (final row
          in journal.records
              .where()
              .scopeKindEqualTo(journal.scope, kind)
              .findAllSync()) {
        final local = liveSyncMapGlitch(jsonDecode(row.data))['local'];
        if (local is! String) continue;
        final id = int.tryParse(local.split('/').last);
        if (id == null) continue;
        if ((local.startsWith('chapter/') && db.chapters.getSync(id) == null) ||
            (local.startsWith('history/') && db.historys.getSync(id) == null) ||
            (local.startsWith('work/') && db.mangas.getSync(id) == null)) {
          staleRecords.add(row);
          continue;
        }
        if (local.startsWith('chapter/')) candidates.add(id);
        if (local.startsWith('history/')) {
          final history = db.historys.getSync(id);
          if (history == null) continue;
          if (history.chapterId == null ||
              db.chapters.getSync(history.chapterId!) == null) {
            if (!_protected(local, pendingOnly: true) &&
                history.chapter.value == null) {
              orphanHistory.add(id);
            }
          } else if (!_protected(local)) {
            candidates.add(history.chapterId!);
          }
        }
      }
    }
    final chapters = <Chapter>[], histories = <int, History>{};
    var protectedDownloads = 0;
    for (final id in candidates) {
      final chapter = db.chapters.getSync(id);
      if (chapter == null ||
          _protected('chapter/$id') ||
          _resolvable(chapter)) {
        continue;
      }
      if (db.downloads.getSync(id) != null ||
          (chapter.archivePath ?? '').isNotEmpty) {
        protectedDownloads++;
        continue;
      }
      final related = db.historys.where().chapterIdEqualTo(id).findAllSync();
      if (related.any((h) => _protected('history/${h.id}'))) continue;
      chapters.add(chapter);
      for (final h in related) {
        histories[h.id!] = h;
      }
    }
    for (final id in orphanHistory) {
      final history = db.historys.getSync(id)!;
      if (_protected('chapter/${history.chapterId}', pendingOnly: true)) {
        continue;
      }
      if (history.chapterId != null &&
          db.downloads.getSync(history.chapterId!) != null) {
        protectedDownloads++;
        continue;
      }
      histories[id] = history;
    }
    chapters.sort((a, b) => a.id!.compareTo(b.id!));
    final ordered = histories.values.toList()
      ..sort((a, b) => a.id!.compareTo(b.id!));
    return (
      chapters: chapters,
      histories: ordered,
      staleRecords: staleRecords..sort((a, b) => a.id.compareTo(b.id)),
      protectedDownloads: protectedDownloads,
    );
  }

  String signature(LiveSyncCleanupPlanGlitch plan) => jsonEncode([
    plan.chapters.map((c) => c.toJson()).toList(),
    plan.histories.map((h) => h.toJson()).toList(),
    plan.staleRecords.map((r) => [r.id, r.key, r.data]).toList(),
  ]);

  void delete(LiveSyncCleanupPlanGlitch approved) {
    if (signature(approved) != signature(preview())) {
      throw const LiveSyncErrorGlitch('cleanup_changed');
    }
    final keys = {
      for (final c in approved.chapters) 'chapter/${c.id}',
      for (final h in approved.histories) 'history/${h.id}',
    };
    final ids = approved.staleRecords.map((r) => r.id).toSet();
    for (final key in keys) {
      ids.addAll(
        journal.records
            .where()
            .entityEqualTo(key)
            .filter()
            .scopeEqualTo(journal.scope)
            .idProperty()
            .findAllSync(),
      );
    }
    for (final row
        in journal.records
            .where()
            .scopeKindEqualTo(journal.scope, 'mapping')
            .findAllSync()) {
      if (keys.contains(jsonDecode(row.data))) ids.add(row.id);
    }
    for (final kind in ['excluded', 'conflict', 'superseded']) {
      for (final row
          in journal.records
              .where()
              .scopeKindEqualTo(journal.scope, kind)
              .findAllSync()) {
        if (keys.contains(liveSyncMapGlitch(jsonDecode(row.data))['local'])) {
          ids.add(row.id);
        }
      }
    }
    journal.db.historys.deleteAllSync(
      approved.histories.map((h) => h.id!).toList(),
    );
    journal.db.chapters.deleteAllSync(
      approved.chapters.map((c) => c.id!).toList(),
    );
    journal.records.deleteAllSync(ids.toList());
  }
}
