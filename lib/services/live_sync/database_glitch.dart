import 'dart:convert';
import 'dart:io';

import 'package:mangayomi/services/live_sync/protocol_v3_glitch.dart';

import 'package:isar_community/isar.dart';
import 'package:mangayomi/models/category.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/history.dart';
import 'package:mangayomi/models/live_sync_record_glitch.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/services/reader/reading_session_glitch.dart';
import 'package:mangayomi/services/live_sync/account_glitch.dart';
import 'package:mangayomi/services/live_sync/apply_glitch.dart';
import 'package:mangayomi/services/live_sync/codec_glitch.dart';
import 'package:mangayomi/services/live_sync/catalog_glitch.dart';
import 'package:mangayomi/services/live_sync/ghost_chapters_glitch.dart';
import 'package:mangayomi/repositories/live_sync_journal_glitch.dart';
import 'package:mangayomi/services/live_sync/outbox_glitch.dart';
import 'package:mangayomi/services/live_sync/diagnostics_glitch.dart';

class LiveSyncDatabaseGlitch {
  LiveSyncDatabaseGlitch(this.journal, this.write);
  final LiveSyncJournalGlitch journal;
  final LiveSyncWriteGlitch write;

  Future<void> repairCatalog(String backupPath) => write(() async {
    if (readingSessionActiveGlitch ||
        journal.getSync('control', 'catalog_repaired')?.data == '2') {
      return;
    }
    if (liveSyncBrokenLinksGlitch(journal).isNotEmpty) {
      await File(backupPath).parent.create(recursive: true);
      await journal.db.copyToFile(backupPath);
      journal.db.writeTxnSync(() => repairLiveSyncCatalogGlitch(journal));
    }
    journal.db.writeTxnSync(() {
      journal.records.putSync(journal.row('control', 'catalog_repaired', 2));
    });
  });

  Future<void> repairGhostChapters() => write(() async {
    if (readingSessionActiveGlitch ||
        journal.getSync('control', 'ghost_chapters_repaired') != null) {
      return;
    }
    journal.db.writeTxnSync(() {
      removeGhostChaptersGlitch(journal);
      journal.records.putSync(
        journal.row('control', 'ghost_chapters_repaired', 1),
      );
    });
  });

  Future<void> seed({
    required bool merge,
    required LiveSyncSettingsGlitch? settings,
    required bool preferLocalSettings,
  }) async {
    final j = journal;
    j.seeding = true;
    try {
      final apply = LiveSyncApplyGlitch(j);
      final codec = LiveSyncCodecGlitch(j);
      void remember(Object value, bool upload) {
        if (upload) {
          j.captureSync(value);
        } else {
          apply.remember(value);
        }
        final key = LiveSyncJournalGlitch.entity(value);
        if (key != null && value is! Source && value is! History) {
          try {
            apply.map(codec.identity(key), key);
          } on LiveSyncErrorGlitch {
            return;
          }
        }
      }

      final categories = await j.db.categorys.where().idProperty().findAll();
      await write(
        () => j.db.writeTxnSync(() {
          for (final value in j.db.categorys.getAllSync(categories)) {
            if (value != null) remember(value, merge);
          }
          final readerSettings = j.db.settings.getSync(227);
          if (readerSettings != null) remember(readerSettings, merge);
          if (settings != null) {
            remember(settings, preferLocalSettings);
          }
        }),
      );
      var last = 0;
      while (true) {
        final works = await j.db.mangas
            .where()
            .idGreaterThan(last)
            .limit(32)
            .idProperty()
            .findAll();
        if (works.isEmpty) break;
        await write(
          () => j.db.writeTxnSync(() {
            for (final work in j.db.mangas.getAllSync(works)) {
              if (work == null || work.isLocalArchive == true) continue;
              final source = work.sourceId == null
                  ? null
                  : j.db.sources.getSync(work.sourceId!);
              if (source != null) apply.remember(source);
              remember(work, merge && work.favorite == true);
            }
          }),
        );
        last = works.last;
        await Future<void>.delayed(Duration.zero);
      }
      final ids = await j.db.chapters
          .filter()
          .isReadEqualTo(true)
          .or()
          .isBookmarkedEqualTo(true)
          .or()
          .lastPageReadIsNotEmpty()
          .idProperty()
          .findAll();
      for (var start = 0; start < ids.length; start += 32) {
        await write(
          () => j.db.writeTxnSync(() {
            for (final chapter in j.db.chapters.getAllSync(
              ids.skip(start).take(32).whereType<int>().toList(),
            )) {
              if (chapter != null) remember(chapter, merge);
            }
          }),
        );
        await Future<void>.delayed(Duration.zero);
      }
      final histories = await j.db.historys.where().idProperty().findAll();
      for (var start = 0; start < histories.length; start += 32) {
        await write(
          () => j.db.writeTxnSync(() {
            for (final history in j.db.historys.getAllSync(
              histories.skip(start).take(32).toList(),
            )) {
              if (history != null) remember(history, merge);
            }
          }),
        );
        await Future<void>.delayed(Duration.zero);
      }
    } finally {
      j.seeding = false;
    }
  }

  Future<void> promoteSnapshot(Map<String, dynamic> progress) async {
    final j = journal;

    if (progress['promoting'] != true) {
      await write(
        () => j.db.writeTxnSync(() {
          j.records.where().scopeKindEqualTo(j.scope, 'server').deleteAllSync();
          j.records.where().scopeKindEqualTo(j.scope, 'apply').deleteAllSync();
          progress['promoting'] = true;
          j.records.putSync(j.row('control', 'snapshot', progress));
        }),
      );
    }
    final apply = LiveSyncApplyGlitch(j);
    while (true) {
      var moved = 0;
      await write(
        () => j.db.writeTxnSync(() {
          final rows = j.records
              .where()
              .scopeKindEqualTo(j.scope, 'staging')
              .limit(128)
              .findAllSync();
          for (final row in rows) {
            apply.stage(liveSyncMapGlitch(jsonDecode(row.data)));
            j.records.deleteSync(row.id);
          }
          moved = rows.length;
        }),
      );
      if (moved == 0) break;
      await Future<void>.delayed(Duration.zero);
    }
    final present = <String>{};
    final serverIds = await j.records
        .where()
        .scopeKindEqualTo(j.scope, 'server')
        .idProperty()
        .findAll();
    for (var start = 0; start < serverIds.length; start += 128) {
      for (final row in await j.records.getAll(
        serverIds.skip(start).take(128).toList(),
      )) {
        if (row != null) present.add(jsonDecode(row.data)['id'] as String);
      }
      await Future<void>.delayed(Duration.zero);
    }
    final remoteIds = await j.records
        .where()
        .scopeKindEqualTo(j.scope, 'remote')
        .idProperty()
        .findAll();
    for (var start = 0; start < remoteIds.length; start += 128) {
      await write(
        () => j.db.writeTxnSync(() {
          for (final remote in j.records.getAllSync(
            remoteIds.skip(start).take(128).toList(),
          )) {
            if (remote == null ||
                present.contains(jsonDecode(remote.data)['id'])) {
              continue;
            }
            j.records.deleteSync(remote.id);
            final local = j.getSync('local', remote.entity);
            if (local == null) continue;
            final value = liveSyncMapGlitch(jsonDecode(local.data));
            final tail = value['tail'] as String?;
            if (tail != null && j.getSync('outbox', tail) == null) {
              value['tail'] = null;
              local.data = jsonEncode(value);
              j.records.putSync(local);
            }
          }
        }),
      );
      await Future<void>.delayed(Duration.zero);
    }

    await write(
      () => j.db.writeTxnSync(() {
        j.records.putSync(j.row('control', 'cursor', progress['cursor']));
        if (progress['protocol'] == 3) {
          final sequence = BigInt.tryParse('${progress['sequence']}');
          if (sequence == null || sequence.isNegative) {
            throw const LiveSyncErrorGlitch('invalid_response');
          }
          final saved = j.getSync('control', 'batch_sequence_v3');
          final local = saved == null
              ? BigInt.zero
              : BigInt.parse(jsonDecode(saved.data) as String);
          if (sequence > local) {
            j.records.putSync(
              j.row('control', 'batch_sequence_v3', '$sequence'),
            );
          }
          j.records.putSync(j.row('control', 'sync_protocol', 3));
        }
        if (progress['library_epoch'] is String) {
          j.records.putSync(
            j.row('control', 'library_epoch', progress['library_epoch']),
          );
        }
        j.records.deleteByKeySync(j.recordKey('control', 'snapshot'));
      }),
    );
  }

  Future<void> apply() async {
    final j = journal;
    final apply = LiveSyncApplyGlitch(j);
    final ids = await j.records
        .where()
        .scopeKindEqualTo(j.scope, 'apply')
        .idProperty()
        .findAll();
    final groups = <String, List<int>>{
      for (final kind in ['category', 'work', 'chapter', 'settings']) kind: [],
    };
    for (var start = 0; start < ids.length; start += 128) {
      for (final row in await j.records.getAll(
        ids.skip(start).take(128).toList(),
      )) {
        if (row == null) continue;
        final data = liveSyncMapGlitch(jsonDecode(row.data));
        groups[data['entity']['kind']]?.add(row.id);
      }
      await Future<void>.delayed(Duration.zero);
    }
    final ordered = groups.values.expand((rows) => rows).toList();
    LiveSyncDiagnosticsGlitch.event(
      'apply.queued',
      counts: {'queued': ids.length},
    );
    final counts = <String, int>{'queued': ids.length, 'consumed': 0};
    for (var start = 0; start < ordered.length; start += 64) {
      final batchCounts = <String, int>{};
      await write(
        () => j.db.writeTxnSync(
          () => apply.batch(() {
            for (final row in j.records.getAllSync(
              ordered.skip(start).take(64).toList(),
            )) {
              if (row == null) continue;
              final data = liveSyncMapGlitch(jsonDecode(row.data));
              if (apply.apply(data, reading: readingSessionActiveGlitch)) {
                j.records.deleteSync(row.id);
                batchCounts.update('consumed', (n) => n + 1, ifAbsent: () => 1);
              } else {
                batchCounts.update(
                  apply.deferredReason ?? 'unknown',
                  (n) => n + 1,
                  ifAbsent: () => 1,
                );
              }
            }
          }),
        ),
      );
      for (final entry in batchCounts.entries) {
        counts.update(
          entry.key,
          (n) => n + entry.value,
          ifAbsent: () => entry.value,
        );
      }
      await Future<void>.delayed(Duration.zero);
    }
    LiveSyncDiagnosticsGlitch.event(
      'apply.summary',
      counts: counts,
      repeated: true,
    );
  }

  Future<bool> stageChanges(
    Map<String, dynamic> response, {
    bool allowDelta = false,
    bool allowFields = false,
    bool socket = false,
  }) async {
    final staged = await write(
      () => journal.db.writeTxnSync(() {
        if (response['from_cursor'] case final String from) {
          final saved = journal.getSync('control', 'cursor');
          if (from != (saved == null ? '' : jsonDecode(saved.data))) {
            throw const LiveSyncErrorGlitch('invalid_response');
          }
        }
        final expanded = liveSyncExpandProgressGlitch(
          journal,
          response,
          'changes',
          allowDelta: allowDelta,
          allowFields: allowFields,
          expectedCursor: response['from_cursor'] as String?,
          socket: socket,
        );
        if (expanded == null) return false;
        final apply = LiveSyncApplyGlitch(journal);
        for (final state in expanded['changes'] as List) {
          apply.stage(liveSyncMapGlitch(state));
        }
        journal.records.putSync(
          journal.row('control', 'cursor', response['next_cursor']),
        );
        for (final key in ['delta_drain', 'field_delta_ready']) {
          if (response['_$key'] case final bool value) {
            journal.records.putSync(journal.row('control', key, value));
          }
        }
        return true;
      }),
    );
    if (!staged) return false;
    LiveSyncDiagnosticsGlitch.event(
      'cursor.saved',
      cursor: response['next_cursor'],
      counts: {'received': (response['changes'] as List).length},
    );
    return true;
  }

  Future<void> stageSnapshot(
    Map<String, dynamic> response,
    Map<String, dynamic> progress,
  ) async {
    final items = response['items'] as List;
    for (var start = 0; start < items.length; start += 128) {
      await write(
        () => journal.db.writeTxnSync(() {
          for (final item in items.skip(start).take(128)) {
            final data = liveSyncMapGlitch(item);
            journal.records.putSync(
              journal.row('staging', data['id'] as String, data),
            );
          }
        }),
      );
    }
    await write(
      () => journal.db.writeTxnSync(() {
        journal.records.putSync(journal.row('control', 'snapshot', progress));
      }),
    );
  }

  Future<void> replaceLocal() async {
    final j = journal;
    bool pending(String key) => j.records
        .where()
        .entityEqualTo(key)
        .filter()
        .scopeEqualTo(j.scope)
        .kindEqualTo('outbox')
        .isNotEmptySync();
    final workIds = await j.db.mangas
        .filter()
        .not()
        .isLocalArchiveEqualTo(true)
        .idProperty()
        .findAll();
    for (final id in workIds) {
      final work = await j.db.mangas.get(id);
      if (work == null) continue;
      await write(
        () => j.db.writeTxnSync(() {
          if (!pending('work/${work.id}')) {
            final current = j.db.mangas.getSync(work.id!);
            if (current != null) {
              current.favorite = false;
              current.categories = [];
              current.lastRead = 0;
              j.db.mangas.putSync(current);
            }
          }
          final pages = <int, int>{};
          final chapterIds = j.db.chapters
              .where()
              .mangaIdEqualToAnyIsRead(work.id)
              .idProperty()
              .findAllSync();
          for (final id in chapterIds) {
            final chapter = j.db.chapters.getSync(id);
            if (chapter == null) continue;
            if (!pending('chapter/${chapter.id}')) {
              chapter.isRead = false;
              chapter.isBookmarked = false;
              chapter.lastPageRead = '';
              j.db.chapters.putSync(chapter);
              if (work.itemType == ItemType.manga) pages[chapter.id!] = 0;
            }
          }
          liveSyncReaderPageIndexesGlitch(j.db, pages);
          for (final history
              in j.db.historys.where().mangaIdEqualTo(work.id).findAllSync()) {
            if (!pending('history/${history.id}')) {
              j.db.historys.deleteSync(history.id!);
            }
          }
        }),
      );
      await Future<void>.delayed(Duration.zero);
    }
    await write(
      () => j.db.writeTxnSync(() {
        final protected = j.db.mangas
            .filter()
            .isLocalArchiveEqualTo(true)
            .findAllSync()
            .expand((m) => m.categories ?? <int>[])
            .toSet();
        for (final category in j.db.categorys.where().findAllSync()) {
          if (!protected.contains(category.id) &&
              !pending('category/${category.id}')) {
            j.db.categorys.deleteSync(category.id!);
          }
        }
      }),
    );
  }
}
