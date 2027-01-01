import 'package:mangayomi/services/live_sync/e2ee_journal_glitch.dart';
import 'package:mangayomi/services/live_sync/local_settings_glitch.dart';

import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:isar_community/isar.dart';
import 'package:mangayomi/models/live_sync_record_glitch.dart';
import 'package:mangayomi/repositories/db_write_queue.dart';
import 'package:mangayomi/services/live_sync/account_glitch.dart';
import 'package:mangayomi/services/live_sync/codec_glitch.dart';
import 'package:mangayomi/repositories/live_sync_journal_glitch.dart';
import 'package:mangayomi/services/live_sync/protocol_v3_glitch.dart';
import 'package:mangayomi/services/live_sync/diagnostics_glitch.dart';

typedef LiveSyncWriteGlitch = Future<T> Function<T>(
  FutureOr<T> Function() action,
);

class LiveSyncOutboxGlitch {
  LiveSyncOutboxGlitch(
    this.journal,
    this.request, {
    this.protocol = 3,
    LiveSyncWriteGlitch? write,
    this.backgroundPush,
  }) : _write = write ?? dbWriteQueue.run {
    if (protocol != 3) throw const LiveSyncErrorGlitch('incompatible_server');
  }
  final LiveSyncJournalGlitch journal;
  final int protocol;
  final Future<Map<String, dynamic>> Function(Map<String, dynamic>) request;
  final LiveSyncWriteGlitch _write;
  final Future<bool> Function()? backgroundPush;
  bool sending = false;
  int _eventLimit = 1000;

  List<LiveSyncRecordGlitch> pending([int limit = 32]) => journal.records
      .where()
      .scopeKindEqualTo(journal.scope, 'outbox')
      .limit(limit)
      .findAllSync();

  Iterable<LiveSyncRecordGlitch> _orderedPending() sync* {
    final visited = <String>{};
    Iterable<LiveSyncRecordGlitch> add(String key) sync* {
      if (!visited.add(key)) return;
      final ids = journal.records
          .where()
          .entityEqualTo(key)
          .filter()
          .scopeEqualTo(journal.scope)
          .kindEqualTo('outbox')
          .idProperty()
          .findAllSync();
      final row = ids.isEmpty ? null : journal.records.getSync(ids.reduce(min));
      if (row == null) return;
      final after = liveSyncMapGlitch(
        liveSyncMapGlitch(jsonDecode(row.data))['after'],
      );
      if (key.startsWith('history/')) {
        yield* add('chapter/${after['chapterId']}');
      }
      if (key.startsWith('chapter/')) yield* add('work/${after['mangaId']}');
      if (key.startsWith('work/')) {
        for (final id in after['categories'] as List? ?? []) {
          yield* add('category/$id');
        }
      }
      yield row;
    }

    for (final row
        in journal.records
            .where()
            .urgentScopeKindEqualTo(true, journal.scope, 'outbox')
            .limit(4)
            .findAllSync()) {
      yield* add(row.entity);
    }
    for (final row in pending(1000)) {
      yield* add(row.entity);
    }
  }

  void _park(
    LiveSyncRecordGlitch row,
    String reason, {
    String? missingLocalKey,
  }) {
    journal.records.putSync(
      journal.row('conflict', row.key, {
        'local': row.entity,
        'event': jsonDecode(row.data),
        'reason': reason,
        'at': DateTime.now().millisecondsSinceEpoch,
        'missing_local_key': ?missingLocalKey,
      }),
    );
    journal.records.deleteSync(row.id);
  }

  Future<bool> push() async {
    if (sending) return false;
    sending = true;
    try {
      return await (backgroundPush?.call() ?? _push());
    } finally {
      sending = false;
    }
  }

  Future<bool> _push() async {
    final batch = <LiveSyncRecordGlitch>[];
    final payload = <Map<String, dynamic>>[];
    Map<String, dynamic>? requestBody;
    final fieldLimit = 1000;
    final byteLimit = 960 * 1024;
    var unchanged = 0;
    var batchStale = false;
    await _write(
      () => journal.db.writeTxnSync(() {
        final archive = E2eeJournalGlitch(journal);
        var savedBatch = journal.getSync('control', 'batch_v3');
        if (savedBatch != null) {
          final request = jsonDecode(savedBatch.data)['request'] as Map;
          if ((request['groups'] as List).any(
            (group) => (group['changes'] as List).any(
              (change) =>
                  group['entity']['kind'] == 'settings' &&
                      group['entity']['url'] == 'glitch' &&
                      E2eeJournalGlitch.secret(change as Map) ||
                  liveSyncLocalMutationGlitch(
                    change as Map,
                    group['entity'] as Map,
                  ),
            ),
          )) {
            journal.records.deleteSync(savedBatch.id);
            journal.records.deleteByKeySync(
              journal.recordKey('control', 'receipt_snapshot_v3'),
            );
            savedBatch = null;
          }
        }
        if (savedBatch != null) {
          final saved = liveSyncMapGlitch(jsonDecode(savedBatch.data));
          requestBody = liveSyncMapGlitch(saved['request']);
          for (final id in saved['rows'] as List) {
            final row = journal.records.getSync(id as int);
            if (row == null || !row.sealed || row.kind != 'outbox') {
              journal.records.deleteByKeySync(
                journal.recordKey('control', 'batch_v3'),
              );
              journal.records.deleteByKeySync(
                journal.recordKey('control', 'receipt_snapshot_v3'),
              );
              batchStale = true;
              return;
            }
            batch.add(row);
          }
          for (final group in requestBody!['groups'] as List) {
            payload.addAll((group['changes'] as List).map(liveSyncMapGlitch));
          }
          return;
        }
        final entities = <String>{};
        final fields = <String>{};
        final codec = LiveSyncCodecGlitch(journal);
        var size = 0;
        final unanswered = <String, bool>{};
        for (final row in _orderedPending()) {
          final after = liveSyncMapGlitch(
            liveSyncMapGlitch(jsonDecode(row.data))['after'],
          );
          final target = row.entity.startsWith('history/')
              ? 'chapter/${after['chapterId']}'
              : row.entity;
          final owner = 'work/${after['mangaId']}';
          if (after['mangaId'] != null &&
              (unanswered[owner] ??=
                  entities.contains(owner) && codec.unanswered(owner))) {
            continue;
          }
          if (!entities.add(target)) continue;
          Map<String, dynamic> event;
          try {
            if (!row.sealed &&
                row.entity == 'settings/glitch' &&
                row.data.contains('client.e2ee.')) {
              archive.preserveSettings(liveSyncMapGlitch(jsonDecode(row.data)));
            }
            event = codec.prepare(row);
          } on LiveSyncErrorGlitch catch (error) {
            _park(row, error.code, missingLocalKey: error.missingLocalKey);
            continue;
          }
          if (row.entity == 'settings/glitch') {
            final changes = event['mutations'] as List;
            final done = (event['acks'] as List?)?.length ?? 0;
            event['mutations'] = [
              ...changes.take(done),
              for (final change in changes.skip(done))
                if (!E2eeJournalGlitch.secret(change as Map)) change,
            ];
            for (final change in changes.skip(done)) {
              if (E2eeJournalGlitch.secret(change as Map)) archive.hold(change);
            }
          }
          var mutations = (event['mutations'] as List)
              .cast<Map<String, dynamic>>()
              .sublist((event['acks'] as List? ?? const []).length);
          if (mutations.isEmpty) {
            _complete(row, event, [
              for (final ack in event['acks'] as List? ?? const [])
                {...liveSyncMapGlitch(ack), 'state': ?event['acked_state']},
            ]);
            unchanged++;
            continue;
          }
          if (mutations.length > fieldLimit) {
            if (batch.isNotEmpty) break;
            mutations = mutations.sublist(0, fieldLimit);
          }
          var bytes = utf8.encode(jsonEncode(mutations)).length;
          if (bytes > byteLimit) {
            var length = 0, size = 2;
            for (final mutation in mutations) {
              final next =
                  utf8.encode(jsonEncode(mutation)).length +
                  (length == 0 ? 0 : 1);
              if (size + next > byteLimit) break;
              size += next;
              length++;
            }
            if (length == 0) {
              _park(row, 'local_change_too_large');
              continue;
            }
            mutations = mutations.sublist(0, length);
            bytes = size;
          }
          final keys = {
            for (final m in mutations)
              '${liveSyncIdentityKeyGlitch(liveSyncMapGlitch(m['entity']))}${m['field']}',
          };
          if (keys.any(fields.contains)) continue;
          if (batch.isNotEmpty &&
              (size + bytes > byteLimit ||
                  payload.length + mutations.length > fieldLimit)) {
            break;
          }
          row.data = jsonEncode(event);
          row.sealed = true;
          journal.records.putSync(row);
          batch.add(row);
          fields.addAll(keys);
          payload.addAll(mutations);
          size += bytes;
          if (payload.length >= fieldLimit || batch.length >= _eventLimit) {
            break;
          }
        }
        if (batch.isNotEmpty) {
          requestBody = liveSyncBatchV3Glitch(journal, payload);
          journal.records.putSync(
            journal.row('control', 'batch_v3', {
              'request': requestBody,
              'rows': batch.map((row) => row.id).toList(),
            }),
          );
        }
      }),
    );
    if (batchStale) {
      throw const LiveSyncErrorGlitch('outbox_changed');
    }
    if (batch.isEmpty) {
      LiveSyncDiagnosticsGlitch.event(
        'push.idle',
        reason: unchanged == 0 ? 'empty' : 'unchanged',
        counts: {'unchanged': unchanged},
        repeated: true,
      );
      return pending(1).isNotEmpty;
    }
    LiveSyncDiagnosticsGlitch.event(
      'push.send',
      request: requestBody!['id'],
      counts: {'rows': batch.length, 'mutations': payload.length},
    );
    Map<String, dynamic> response;
    try {
      response = await request(requestBody!);
      if (response['sequence'] != requestBody!['sequence']) {
        throw const LiveSyncErrorGlitch('invalid_response');
      }
      if (response['id'] != requestBody!['id']) {
        throw const LiveSyncErrorGlitch('invalid_response');
      }
      if (response['resnapshot'] == true) {
        if (journal.getSync('control', 'receipt_snapshot_v3')?.data !=
            jsonEncode(requestBody!['id'])) {
          throw const LiveSyncErrorGlitch('receipt_snapshot_required');
        }
        response = {
          ...response,
          'states': [
            for (final row in batch)
              if (journal.getSync(
                    'server',
                    row.entity.startsWith('history/')
                        ? 'chapter/${jsonDecode(row.data)['after']['chapterId']}'
                        : row.entity,
                  )
                  case final state?)
                jsonDecode(state.data),
          ],
        };
      }
      final states = response['states'];
      if (states is! List || response['acks'] is! List) {
        throw const LiveSyncErrorGlitch('invalid_response');
      }
      final byId = {
        for (final raw in states)
          liveSyncMapGlitch(raw)['id']: liveSyncMapGlitch(raw),
      };
      response = {
        ...response,
        'acks': [
          for (final raw in response['acks'] as List)
            {
              ...liveSyncMapGlitch(raw),
              if (byId[raw['state_id']] != null) 'state': byId[raw['state_id']],
            },
        ],
      };
    } on LiveSyncErrorGlitch catch (error) {
      LiveSyncDiagnosticsGlitch.event(
        'push.failed',
        reason: error.code,
        request: requestBody!['id'],
        repeated: true,
      );
      if ((batch.length > 1 &&
              ['batch_too_large', 'invalid_batch'].contains(error.code)) ||
          (error.code == 'invalid_batch' && payload.length > fieldLimit)) {
        _eventLimit = max(1, batch.length ~/ 2);
        await _write(
          () => journal.db.writeTxnSync(() {
            journal.records.deleteByKeySync(
              journal.recordKey('control', 'batch_v3'),
            );
          }),
        );
        return true;
      }
      if (![
        'identity_conflict',
        'mutation_id_reused',
        'request_too_large',
        'batch_too_large',
        'invalid_batch',
      ].contains(error.code)) {
        rethrow;
      }
      await _write(
        () => journal.db.writeTxnSync(() {
          for (final row in batch) {
            final saved = journal.records.getSync(row.id);
            if (saved?.kind != 'outbox' || saved?.data != row.data) continue;
            _park(row, error.code, missingLocalKey: error.missingLocalKey);
          }
          journal.records.deleteByKeySync(
            journal.recordKey('control', 'batch_v3'),
          );
        }),
      );
      return true;
    }
    final rawAcks = response['acks'];
    if (rawAcks is! List || rawAcks.length != payload.length) {
      throw const LiveSyncErrorGlitch('invalid_response');
    }
    final acknowledgments = <String, Map<String, dynamic>>{};
    for (var i = 0; i < payload.length; i++) {
      final ack = liveSyncMapGlitch(rawAcks[i]);
      if (ack['id'] != payload[i]['id'] ||
          ![
            'accepted',
            'conflict',
            'stale_deleted',
            'invalid',
          ].contains(ack['status']) ||
          ack['revision'] is! String) {
        throw const LiveSyncErrorGlitch('invalid_response');
      }
      acknowledgments[ack['id'] as String] = ack;
    }
    var ackStale = false;
    await _write(
      () => journal.db.writeTxnSync(() {
        for (final row in batch) {
          final saved = journal.records.getSync(row.id);
          if (saved?.kind == 'parked') continue;
          if (saved == null || !saved.sealed || saved.data != row.data) {
            journal.records.deleteByKeySync(
              journal.recordKey('control', 'batch_v3'),
            );
            journal.records.deleteByKeySync(
              journal.recordKey('control', 'receipt_snapshot_v3'),
            );
            ackStale = true;
            return;
          }
          final event = liveSyncMapGlitch(jsonDecode(row.data));
          final mutations = event['mutations'] as List;
          final earlier = (event.remove('acks') as List? ?? const [])
              .map(liveSyncMapGlitch)
              .toList();
          final state = event.remove('acked_state');
          final acks = [
            for (final ack in earlier) {...ack, 'state': ?state},
            for (final m in mutations.skip(earlier.length))
              ?acknowledgments[m['id']],
          ];
          if (acks.length < mutations.length) {
            row.data = jsonEncode({
              ...event,
              'acks': [
                for (final ack in acks) {...ack}..remove('state'),
              ],
              'acked_state': ?acks.last['state'] ?? state,
            });
            journal.records.putSync(row);
            continue;
          }
          _complete(row, event, acks);
        }
        journal.records.deleteByKeySync(
          journal.recordKey('control', 'receipt_snapshot_v3'),
        );
        journal.records.deleteByKeySync(
          journal.recordKey('control', 'batch_v3'),
        );
      }),
    );
    if (ackStale) {
      throw const LiveSyncErrorGlitch('outbox_changed');
    }
    _eventLimit = min(1000, _eventLimit * 2);
    final counts = <String, int>{};
    for (final ack in acknowledgments.values) {
      counts.update(ack['status'] as String, (n) => n + 1, ifAbsent: () => 1);
      final reason = ack['reason'];
      if (reason is String &&
          LiveSyncDiagnosticsGlitch.reasons.contains(reason)) {
        counts.update(reason, (n) => n + 1, ifAbsent: () => 1);
      }
    }
    LiveSyncDiagnosticsGlitch.event(
      'push.committed',
      request: requestBody!['id'],
      counts: counts,
    );
    return true;
  }

  void _complete(
    LiveSyncRecordGlitch row,
    Map<String, dynamic> event,
    List<Map<String, dynamic>> acks,
  ) {
    final accepted = <String, dynamic>{};
    final conflicts = <Map<String, dynamic>>[];
    Map<String, dynamic>? latest;
    final mutations = (event['mutations'] as List? ?? [])
        .cast<Map<String, dynamic>>();
    for (var i = 0; i < acks.length; i++) {
      final ack = acks[i];
      final state = liveSyncMapGlitch(ack['state']);
      if (state.isNotEmpty) latest = state;
      if (ack['status'] == 'accepted') {
        final field = mutations[i]['field'] as String;
        final current = liveSyncMapGlitch(state['fields'])[field];
        final revision = field == 'lifecycle'
            ? state['lifecycle_revision']
            : liveSyncMapGlitch(current)['revision'];
        if (revision == ack['revision']) {
          accepted[field] = current;
        }
      } else if (row.entity == 'settings/glitch' &&
          E2eeJournalGlitch.secret(mutations[i])) {
        E2eeJournalGlitch(journal).hold(mutations[i]);
      } else {
        conflicts.add({'mutation': mutations[i], 'ack': ack});
      }
    }
    if (latest != null) {
      final key = row.entity.startsWith('history/')
          ? 'chapter/${liveSyncMapGlitch(event['after'])['chapterId']}'
          : row.entity;
      final saved = journal.getSync('server', key);
      if (saved == null ||
          BigInt.parse(
                liveSyncMapGlitch(jsonDecode(saved.data))['revision'] as String,
              ) <=
              BigInt.parse(latest['revision'] as String)) {
        journal.records.putSync(journal.row('server', key, latest));
        journal.records.putSync(journal.row('apply', key, latest));
      }
      final old = journal.getSync('remote', key);
      final basis = old == null
          ? liveSyncMapGlitch(event['basis'])
          : liveSyncMapGlitch(jsonDecode(old.data));
      journal.records.putSync(
        journal.row('remote', key, _advance(basis, latest, accepted)),
      );
    }
    if (conflicts.isNotEmpty) {
      journal.records.putSync(
        journal.row('conflict', row.key, {
          'local': row.entity,
          'event': event,
          'conflicts': conflicts,
          'at': DateTime.now().millisecondsSinceEpoch,
          'reason':
              conflicts.first['ack']['reason'] ??
              conflicts.first['ack']['status'],
        }),
      );
    }
    final descendants = journal.records
        .where()
        .entityEqualTo(row.entity)
        .filter()
        .scopeEqualTo(journal.scope)
        .kindEqualTo('outbox')
        .findAllSync();
    for (final child in descendants) {
      if (child.id == row.id || child.sealed) continue;
      final data = liveSyncMapGlitch(jsonDecode(child.data));
      if (data['predecessor'] != event['id']) continue;
      if (latest != null &&
          (!row.entity.startsWith('history/') ||
              data['after']?['chapterId'] == event['after']?['chapterId'])) {
        data['basis'] = _advance(
          liveSyncMapGlitch(data['basis']),
          latest,
          accepted,
        );
      }
      data['predecessor'] = null;
      child.data = jsonEncode(data);
      journal.records.putSync(child);
    }
    journal.records.deleteSync(row.id);
  }

  Map<String, dynamic> _advance(
    Map<String, dynamic> basis,
    Map<String, dynamic> latest,
    Map<String, dynamic> accepted,
  ) {
    if (accepted.isEmpty) return basis;
    if (!liveSyncStateMatchesGlitch(
      latest,
      liveSyncMapGlitch(basis['entity']),
    )) {
      basis = {};
    }
    final fields = liveSyncMapGlitch(basis['fields']);
    for (final entry in accepted.entries) {
      if (entry.key != 'lifecycle' && entry.value != null) {
        fields[entry.key] = entry.value;
      }
    }
    return {
      ...basis,
      for (final key in [
        'id',
        'entity',
        'generation',
        'work_generation',
        'lifecycle_revision',
        'revision',
        'aliases',
      ])
        if (latest.containsKey(key)) key: latest[key],
      'read_generation': accepted.containsKey('read_state')
          ? latest['read_generation']
          : basis['read_generation'] ?? '1',
      'deleted': accepted.containsKey('lifecycle')
          ? latest['deleted']
          : basis['deleted'] ?? false,
      'fields': fields,
    };
  }
}
