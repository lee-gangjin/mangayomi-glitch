import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/glitch/models/live_sync_record_glitch.dart';
import 'package:mangayomi/glitch/repositories/live_sync_journal_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/account_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/apply_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/codec_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/runtime_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/diagnostics_glitch.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/history.dart';
import 'package:mangayomi/models/manga.dart';

const liveSyncRetryReasonsGlitch = {
  'missing_local_identity',
  'invalid_identity',
  'identity_changed',
  'local_change_too_large',
  'identity_conflict',
  'media_unknown',
  'stale_deleted',
};

class LiveSyncUnsyncedItemGlitch {
  const LiveSyncUnsyncedItemGlitch({
    required this.reason,
    required this.kind,
    required this.title,
    this.chapter,
    this.source,
    this.other,
    this.at,
    this.mangaId,
    this.rowId,
    this.retry = false,
    this.blocked = 'none',
  });
  final String reason;
  final String kind;
  final String title;
  final String? chapter;
  final String? source;
  final String? other;
  final int? at;
  final int? mangaId;
  final int? rowId;
  final bool retry;
  final String blocked;
}

String liveSyncUnsyncedReasonGlitch(Map<String, dynamic> data) {
  final missing = data['missing_local_key'];
  if (missing is String && data['reason'] == 'missing_local_identity') {
    return 'missing_local_${missing.split('/').first}';
  }
  return data['reason'] as String? ?? 'sync_failed';
}

List<List<Manga>> liveSyncDuplicateWorksGlitch(
  Isar db, {
  bool lenient = false,
}) {
  final groups = <String, List<Manga>>{};
  for (final work
      in db.mangas
          .filter()
          .sourceIdIsNotNull()
          .not()
          .isLocalArchiveEqualTo(true)
          .findAllSync()) {
    try {
      final local = normalizeLiveSyncURLGlitch(
        work.link ?? '',
        lenient: lenient,
      );
      final url =
          (lenient ? lenientLiveSyncURLGlitch : serverLiveSyncURLGlitch)(
            local,
          ) ??
          local;
      (groups[jsonEncode([work.sourceId, url])] ??= []).add(work);
    } catch (_) {}
  }
  return [
    for (final group in groups.values)
      if (group.length > 1) group,
  ];
}

List<LiveSyncUnsyncedItemGlitch> liveSyncUnsyncedItemsGlitch(
  LiveSyncJournalGlitch j, {
  List<List<Manga>>? duplicates,
}) {
  final works = <int, Manga?>{};
  Manga? work(Object? id) =>
      id is int ? works.putIfAbsent(id, () => j.db.mangas.getSync(id)) : null;
  final lenient = j.lenientIdentities;
  LiveSyncUnsyncedItemGlitch describe(
    String local,
    Map<String, dynamic> after,
    String reason, {
    int? at,
    int? rowId,
    bool report = false,
    String? name,
    Object? stored,
  }) {
    final kind = local.split('/').first;
    final id = int.tryParse(local.split('/').last);
    final manga = switch (kind) {
      'work' => work(id),
      'chapter' || 'history' => work(after['mangaId']),
      _ => null,
    };
    final chapter = kind == 'history'
        ? j.db.chapters.getSync(after['chapterId'] as int? ?? -1)?.name
        : kind == 'chapter'
        ? after['name'] as String?
        : null;
    final retry =
        !report &&
        rowId != null &&
        liveSyncRetryReasonsGlitch.contains(stored ?? reason) &&
        (reason != 'invalid_identity' || lenient);
    return LiveSyncUnsyncedItemGlitch(
      reason: reason,
      kind: kind,
      title:
          manga?.name ??
          (kind == 'chapter' || kind == 'history'
              ? null
              : after['name'] as String?) ??
          name ??
          local,
      chapter: chapter,
      source: manga?.source ?? after['source'] as String?,
      at: at,
      mangaId: manga?.id,
      rowId: rowId,
      retry: retry,
      blocked: retry
          ? 'none'
          : report
          ? 'report'
          : reason == 'invalid_identity'
          ? 'server'
          : 'manual',
    );
  }

  final items = <LiveSyncUnsyncedItemGlitch>[];
  for (final kind in ['excluded', 'conflict']) {
    for (final row
        in j.records.where().scopeKindEqualTo(j.scope, kind).findAllSync()) {
      final data = liveSyncMapGlitch(jsonDecode(row.data));
      final event = liveSyncMapGlitch(data['event']);
      final after = liveSyncMapGlitch(event['after']);
      items.add(
        describe(
          data['local'] as String? ?? row.entity,
          after.isEmpty ? liveSyncMapGlitch(event['before']) : after,
          liveSyncUnsyncedReasonGlitch(data),
          at: data['at'] as int?,
          rowId: row.id,
          stored: data['reason'],
        ),
      );
    }
  }
  final failure = j.getSync('control', 'library_replace_failure');
  if (failure != null) {
    for (final raw
        in liveSyncMapGlitch(jsonDecode(failure.data))['items'] as List? ??
            const []) {
      final item = liveSyncMapGlitch(raw);
      final local = item['local'] as String? ?? 'replace/0';
      final id = int.tryParse(local.split('/').last);
      final object = switch (local.split('/').first) {
        'chapter' => j.db.chapters.getSync(id ?? -1),
        'history' => j.db.historys.getSync(id ?? -1),
        _ => null,
      };
      items.add(
        describe(
          local,
          object == null ? const {} : LiveSyncJournalGlitch.value(object),
          liveSyncUnsyncedReasonGlitch(item),
          report: true,
          name: item['name'] as String?,
        ),
      );
    }
  }
  for (final group
      in duplicates ?? liveSyncDuplicateWorksGlitch(j.db, lenient: lenient)) {
    for (final member in group) {
      works[member.id!] = member;
      final other = group.firstWhere((candidate) => candidate.id != member.id);
      items.add(
        LiveSyncUnsyncedItemGlitch(
          reason: 'duplicate',
          kind: 'work',
          title: member.name ?? 'work/${member.id}',
          source: member.source,
          other: '${other.name ?? ''} (${other.link ?? ''})',
          mangaId: member.id,
          blocked: 'manual',
        ),
      );
    }
  }
  final counts = <String, int>{'total': items.length};
  for (final item in items) {
    final reason = LiveSyncDiagnosticsGlitch.reasons.contains(item.reason)
        ? item.reason
        : 'unknown';
    counts.update(reason, (n) => n + 1, ifAbsent: () => 1);
  }
  LiveSyncDiagnosticsGlitch.event(
    'unsynced.summary',
    counts: counts,
    repeated: true,
  );
  return items;
}

Map<String, List<LiveSyncUnsyncedItemGlitch>> liveSyncUnsyncedGroupsGlitch(
  List<LiveSyncUnsyncedItemGlitch> items,
) {
  final groups = <String, List<LiveSyncUnsyncedItemGlitch>>{};
  for (final item in items) {
    (groups[item.reason] ??= []).add(item);
  }
  return groups;
}

void liveSyncRetryKnownMediaGlitch(
  LiveSyncJournalGlitch j,
  Object? Function(String key) local,
) {
  final retried = <String>{};
  for (final row
      in j.records
          .where()
          .scopeKindEqualTo(j.scope, 'excluded')
          .filter()
          .dataContains('"media_unknown"')
          .findAllSync()) {
    final data = liveSyncMapGlitch(jsonDecode(row.data));
    final after = liveSyncMapGlitch(liveSyncMapGlitch(data['event'])['after']);
    if (data['reason'] == 'media_unknown' &&
        !LiveSyncCodecGlitch(j).mediaUnknown('work/${after['mangaId']}')) {
      liveSyncRetryRowGlitch(j, row, retried, local);
    }
  }
}

void liveSyncRetryRowGlitch(
  LiveSyncJournalGlitch j,
  LiveSyncRecordGlitch row,
  Set<String> retried,
  Object? Function(String key) local,
) {
  final data = liveSyncMapGlitch(jsonDecode(row.data));
  if (!liveSyncRetryReasonsGlitch.contains(data['reason'])) return;
  final key = data['local'] as String;
  if (retried.contains(key)) {
    j.records.deleteSync(row.id);
    return;
  }
  final current = local(key);
  LiveSyncRecordGlitch? retry;
  try {
    if (current == null) {
      throw const LiveSyncErrorGlitch('missing_local_identity');
    }
    j.captureDependenciesSync(current);
    if (current is History) {
      final chapter = j.db.chapters.getSync(current.chapterId ?? -1);
      final remote = j.getSync('remote', 'chapter/${current.chapterId}');
      if (chapter != null &&
          remote != null &&
          jsonDecode(remote.data)['deleted'] == true &&
          !LiveSyncApplyGlitch(j).hasPending('chapter/${chapter.id}')) {
        j.captureSync(chapter, force: true);
      }
    }
    final id = liveSyncIDGlitch();
    final event = <String, dynamic>{
      ...liveSyncMapGlitch(data['event']),
      'id': id,
      'after': LiveSyncJournalGlitch.value(current),
      'before': null,
      'predecessor': null,
      'basis': j.getSync('remote', key) == null
          ? null
          : jsonDecode(j.getSync('remote', key)!.data),
      if (current is Chapter ||
          (current is Manga &&
              current.favorite == true &&
              !LiveSyncApplyGlitch(j).hasPending(key)))
        'readd': true,
    }..remove('mutations');
    retry = j.row('outbox', key, event)..key = j.recordKey('outbox', id);
    j.records.putSync(retry);
    LiveSyncCodecGlitch(j).identity(key, LiveSyncJournalGlitch.value(current));
    j.records.deleteSync(row.id);
    retried.add(key);
  } on LiveSyncErrorGlitch catch (error) {
    if (retry != null) j.records.deleteSync(retry.id);
    row.kind = 'excluded';
    row.key = j.recordKey('excluded', row.entity);
    row.data = jsonEncode({...data, 'reason': error.code});
    j.records.putSync(row);
  }
}

final liveSyncUnsyncedProviderGlitch =
    StreamProvider.autoDispose<List<LiveSyncUnsyncedItemGlitch>>((ref) {
      ref.watch(liveSyncAccountProviderGlitch.select((state) => state.session));
      final items = StreamController<List<LiveSyncUnsyncedItemGlitch>>();
      var dirty = true;
      List<List<Manga>>? duplicates;
      bool? lenient;
      LiveSyncJournalGlitch? watched;
      StreamSubscription<void>? watch;
      StreamSubscription<void>? works;
      void refresh() {
        final j = ref.read(liveSyncRuntimeProviderGlitch.notifier).journal;
        if (j != watched) {
          watch?.cancel();
          works?.cancel();
          watch = j?.records.watchLazy().listen((_) => dirty = true);
          works = j?.db.mangas.watchLazy().listen((_) {
            duplicates = null;
            dirty = true;
          });
          watched = j;
          duplicates = null;
          dirty = true;
        }
        if (!dirty) return;
        dirty = false;
        if (j == null) return items.add(const []);
        if (lenient != j.lenientIdentities) duplicates = null;
        lenient = j.lenientIdentities;
        duplicates ??= liveSyncDuplicateWorksGlitch(j.db, lenient: lenient!);
        items.add(liveSyncUnsyncedItemsGlitch(j, duplicates: duplicates));
      }

      final timer = Timer.periodic(
        const Duration(seconds: 3),
        (_) => refresh(),
      );
      ref.onDispose(() {
        timer.cancel();
        watch?.cancel();
        works?.cancel();
        items.close();
      });
      refresh();
      return items.stream;
    });
