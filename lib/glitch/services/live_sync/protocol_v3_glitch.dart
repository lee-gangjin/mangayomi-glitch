import 'dart:convert';

import 'package:mangayomi/glitch/services/live_sync/codec_glitch.dart';
import 'package:mangayomi/glitch/repositories/live_sync_journal_glitch.dart';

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
  bool socket = false,
}) {
  final states = response[key];
  if (states is! List) return null;
  List<dynamic>? expanded;
  for (var i = 0; i < states.length; i++) {
    final state = states[i];
    if (state is! Map) return null;
    if (!state.containsKey('delta')) continue;
    if (!allowDelta || state['delta'] != true || state['deleted'] != false) {
      return null;
    }
    final entity = liveSyncMapGlitch(state['entity']);
    final fields = liveSyncMapGlitch(state['fields']);
    final progress = liveSyncMapGlitch(fields['progress']);
    if (entity['kind'] != 'chapter' ||
        fields.length != 1 ||
        progress['revision'] is! String ||
        progress['value'] is! Map ||
        socket && progress['revision'] != state['revision']) {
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
          'work_generation',
          'read_generation',
          'lifecycle_revision',
        ].any((k) => state[k] is! String || state[k] != base[k])) {
      return null;
    }
    final revision = BigInt.tryParse('${state['revision']}');
    if (revision == null ||
        revision <= BigInt.parse(base['revision'] as String)) {
      return null;
    }
    expanded ??= List.of(states);
    expanded[i] = {
      ...liveSyncMapGlitch(state),
      'fields': {...liveSyncMapGlitch(base['fields']), ...fields},
    }..remove('delta');
  }
  return expanded == null ? response : {...response, key: expanded};
}
