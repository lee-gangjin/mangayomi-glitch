import 'dart:convert';

import 'package:mangayomi/services/live_sync/diagnostics_glitch.dart';

import 'package:mangayomi/services/live_sync/codec_glitch.dart';
import 'package:mangayomi/repositories/live_sync_journal_glitch.dart';

Map<String, dynamic> liveSyncBatchV3Glitch(
  LiveSyncJournalGlitch journal,
  List<Map<String, dynamic>> mutations,
) {
  final groups = <Map<String, dynamic>>[];
  String? previousIdentity;
  for (final mutation in mutations) {
    final identity = {
      for (final key in ['entity', 'generation', 'work_generation'])
        if (mutation.containsKey(key)) key: mutation[key],
    };
    final encodedIdentity = jsonEncode(identity);
    if (previousIdentity != encodedIdentity) {
      groups.add({...identity, 'changes': <Map<String, dynamic>>[]});
      previousIdentity = encodedIdentity;
    }
    (groups.last['changes'] as List).add({
      for (final entry in mutation.entries)
        if (!identity.containsKey(entry.key) && entry.key != 'device_seq')
          entry.key: entry.value,
    });
  }
  final saved = journal.getSync('control', 'batch_sequence_v3');
  final sequence = saved == null
      ? BigInt.zero
      : BigInt.parse(jsonDecode(saved.data) as String);
  final next = '${sequence + BigInt.one}';
  journal.records.putSync(journal.row('control', 'batch_sequence_v3', next));
  final cursor = journal.getSync('control', 'cursor');
  return {
    'id': liveSyncIDGlitch(),
    'sequence': next,
    'cursor': cursor == null ? '' : jsonDecode(cursor.data),
    if (journal.getSync('control', 'library_epoch') case final epoch?)
      'library_epoch': jsonDecode(epoch.data),
    'groups': groups,
  };
}

Map<String, dynamic>? liveSyncExpandProgressGlitch(
  LiveSyncJournalGlitch journal,
  Map<String, dynamic> response,
  String key, {
  required bool allowDelta,
  bool allowFields = false,
  String? expectedCursor,
  bool socket = false,
}) {
  final elapsed = Stopwatch()..start();
  final states = response[key];
  if (states is! List) return null;
  final ids = <Object?>{};
  if (states.any((state) => state is Map && state.containsKey('delta'))) {
    for (final state in states) {
      if (state is! Map || !ids.add(state['id'])) return null;
    }
  }
  List<dynamic>? expanded;
  for (var i = 0; i < states.length; i++) {
    final state = states[i];
    if (state is! Map) return null;
    if (!state.containsKey('delta')) continue;
    if (!allowDelta || state['delta'] != true || state['deleted'] != false) {
      return null;
    }
    if (expectedCursor != null) {
      final cursor = journal.getSync('control', 'cursor');
      if (cursor == null || jsonDecode(cursor.data) != expectedCursor) {
        return null;
      }
    }
    final entity = liveSyncMapGlitch(state['entity']);
    final fields = liveSyncMapGlitch(state['fields']);
    final progress = liveSyncMapGlitch(fields['progress']);
    if (!allowFields &&
        (entity['kind'] != 'chapter' ||
            fields.length != 1 ||
            progress['revision'] is! String ||
            progress['value'] is! Map ||
            socket && progress['revision'] != state['revision'])) {
      return null;
    }
    final mapping = journal.getSync(
      'mapping',
      liveSyncIdentityKeyGlitch(entity),
    );
    final local = mapping == null
        ? 'unmapped/${state['id']}'
        : jsonDecode(mapping.data) as String;
    final saved = journal.getSync('server', local);
    if (saved == null) return null;
    final base = liveSyncMapGlitch(jsonDecode(saved.data));
    if (base['deleted'] != false ||
        base['fields'] is! Map ||
        !liveSyncStateMatchesGlitch(base, entity) ||
        [
          'id',
          'generation',
          if (!allowFields) 'work_generation',
          if (!allowFields) 'read_generation',
          'lifecycle_revision',
        ].any((k) => state[k] is! String || state[k] != base[k]) ||
        allowFields &&
            (state['work_generation'] != base['work_generation'] ||
                state['read_generation'] is! String)) {
      return null;
    }
    final revision = BigInt.tryParse('${state['revision']}');
    if (revision == null ||
        revision <= BigInt.parse(base['revision'] as String)) {
      return null;
    }
    if (allowFields &&
        fields.entries.any((entry) {
          final field = entry.value;
          if (field is! Map ||
              field['revision'] is! String ||
              !field.containsKey('value')) {
            return true;
          }
          final changed = BigInt.tryParse(field['revision'] as String);
          return changed == null ||
              changed <= BigInt.zero ||
              changed > revision;
        })) {
      return null;
    }
    expanded ??= List.of(states);
    expanded[i] = {
      ...liveSyncMapGlitch(state),
      'fields': {...liveSyncMapGlitch(base['fields']), ...fields},
    }..remove('delta');
  }
  if (expanded != null && expanded.length > 32) {
    LiveSyncDiagnosticsGlitch.event(
      'delta.expanded',
      counts: {'ms': elapsed.elapsedMilliseconds, 'received': expanded.length},
    );
  }
  return expanded == null ? response : {...response, key: expanded};
}
