import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/glitch/models/live_sync_record_glitch.dart';
import 'package:mangayomi/glitch/repositories/live_sync_journal_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/codec_glitch.dart';

class E2eeJournalGlitch {
  E2eeJournalGlitch(this.journal);
  final LiveSyncJournalGlitch journal;
  static const _prefix = 'preference.client.e2ee.';
  static const _pending = 'e2ee_pending';
  late final _store = LiveSyncJournalGlitch(journal.db, _scope());
  String _scope() {
    final scope = journal.scope;
    if (scope.startsWith('[') && scope.endsWith(']')) {
      final parts = jsonDecode(scope) as List;
      if (parts.length >= 2) return jsonEncode(['e2ee', parts[0], parts[1]]);
    }
    return jsonEncode(['e2ee', scope]);
  }

  bool get migrated => _store.getSync('control', 'e2ee_fresh_v1') != null;
  List<LiveSyncRecordGlitch> get pending => _store.records
      .where()
      .scopeKindEqualTo(_store.scope, _pending)
      .findAllSync();

  static bool secret(Map change) =>
      change['field'] is String &&
      (change['field'] as String).startsWith(_prefix);
  LiveSyncRecordGlitch _pendingRow(Map change) {
    final data = {'field': change['field'], 'value': change['value']};
    final id = sha256.convert(utf8.encode(jsonEncode(data))).toString();
    return _store.row(_pending, id, data);
  }

  void hold(Map change) {
    final row = _pendingRow(change);
    if (_store.getSync(_pending, row.entity) == null) {
      _store.records.putSync(row);
    }
  }

  void mark() {
    if (migrated) return;
    _store.records.putSync(_store.row('control', 'e2ee_fresh_v1', true));
    _preserve();
  }

  bool _preserve() {
    var found = false;
    for (final row
        in journal.records
            .where()
            .scopeKindEqualTo(journal.scope, 'outbox')
            .or()
            .scopeKindEqualTo(journal.scope, 'conflict')
            .filter()
            .dataContains('client.e2ee.')
            .findAllSync()) {
      final event = liveSyncMapGlitch(jsonDecode(row.data));
      if (row.kind == 'conflict') {
        if (event['local'] != 'settings/glitch') continue;
        for (final entry in event['conflicts'] as List? ?? []) {
          final change = liveSyncMapGlitch(entry['mutation']);
          if (secret(change)) {
            found = true;
            hold(change);
          }
        }
        continue;
      }
      if (row.entity != 'settings/glitch') continue;
      if (row.sealed) {
        for (final change in (event['mutations'] as List).skip(
          (event['acks'] as List?)?.length ?? 0,
        )) {
          if (secret(change as Map)) {
            found = true;
            hold(change);
          }
        }
      } else {
        if (preserveSettings(event)) found = true;
      }
    }
    return found;
  }

  Iterable<LiveSyncRecordGlitch> pendingSettings(
    Map<String, dynamic> event,
  ) sync* {
    final after = liveSyncMapGlitch(event['after']);
    final before = liveSyncMapGlitch(event['before']);
    for (final e in after.entries) {
      if (e.key.startsWith('client.e2ee.') &&
          jsonEncode(before[e.key]) != jsonEncode(e.value)) {
        yield _pendingRow({
          'field': 'preference.${e.key}',
          'value': {'value': e.value},
        });
      }
    }
  }

  bool preserveSettings(Map<String, dynamic> event) {
    final rows = pendingSettings(event).toList();
    if (rows.isEmpty) return false;
    _store.records.putAllSync(rows);
    return true;
  }

  bool preserveDetached() {
    if (journal.getSync('control', 'e2ee_preserved') != null) return true;
    if (!_preserve()) return false;
    journal.records.putSync(journal.row('control', 'e2ee_preserved', true));
    return true;
  }

  bool separate(LiveSyncRecordGlitch row, Map<String, dynamic> data) {
    if (data['local'] != 'settings/glitch' || data['conflicts'] is! List) {
      return false;
    }
    final conflicts = data['conflicts'] as List;
    final previous = conflicts.length;
    conflicts.removeWhere((entry) {
      final change = liveSyncMapGlitch(entry['mutation']);
      if (!secret(change)) {
        return false;
      }
      hold(change);
      return true;
    });
    if (previous == conflicts.length) return false;
    if (conflicts.isEmpty) {
      journal.records.deleteSync(row.id);
      return true;
    }
    data['reason'] =
        conflicts.first['ack']['reason'] ?? conflicts.first['ack']['status'];
    row.data = jsonEncode(data);
    journal.records.putSync(row);
    return false;
  }
}
