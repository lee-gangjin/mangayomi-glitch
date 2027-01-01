import 'dart:convert';

import 'package:isar_community/isar.dart';
import 'package:mangayomi/providers/browse_layout_glitch.dart';
import 'package:mangayomi/repositories/live_sync_journal_glitch.dart';
import 'package:mangayomi/services/live_sync/codec_glitch.dart';
import 'package:mangayomi/services/live_sync/glitch_options_glitch.dart';
import 'package:mangayomi/models/source.dart';

typedef SettingEntrySpaceGlitch = ({String prefix, String whole, String part});

const settingEntrySpacesGlitch = <SettingEntrySpaceGlitch>[
  (prefix: 'extension_exit.', whole: 'extension_exit', part: ''),
  (prefix: 'extension_reading.', whole: 'extension_reading', part: ''),
  (
    prefix: 'extension_upscale.manga.',
    whole: 'extension_upscale',
    part: 'manga',
  ),
  (
    prefix: 'extension_upscale.video.',
    whole: 'extension_upscale',
    part: 'video',
  ),
];
const browsePinPrefixGlitch = 'browse_pin.';
const settingEntryLimitGlitch = 1000;

SettingEntrySpaceGlitch? settingEntrySpaceGlitch(String key) {
  for (final space in settingEntrySpacesGlitch) {
    if (key.startsWith(space.prefix)) return space;
  }
  return null;
}

bool wholeSettingEntriesGlitch(String key) =>
    settingEntrySpacesGlitch.any((space) => space.whole == key);

String? settingEntryGroupGlitch(String key) =>
    key.startsWith(browsePinPrefixGlitch)
    ? 'browse_settings'
    : settingEntrySpaceGlitch(key)?.whole;

bool validSettingEntryGlitch(String key, dynamic value) {
  if (key.startsWith(browsePinPrefixGlitch)) {
    return RegExp(r'^[a-f0-9]{64}$')
            .hasMatch(key.substring(browsePinPrefixGlitch.length)) &&
        (value == null || value == true);
  }
  final space = settingEntrySpaceGlitch(key);
  if (space == null) return false;
  final id = key.substring(space.prefix.length);
  if (int.tryParse(id)?.toString() != id) return false;
  if (value == null) return true;
  final one = {id: value};
  return validLiveSyncGlitchOptionGlitch(space.whole, switch (space.part) {
    '' => one,
    'manga' => {'manga': one, 'video': const <String, dynamic>{}},
    _ => {'manga': const <String, dynamic>{}, 'video': one},
  });
}

Map<String, dynamic> _partGlitch(dynamic whole, String part) =>
    liveSyncMapGlitch(part.isEmpty || whole is! Map ? whole : whole[part]);

dynamic _fieldGlitch(Map<String, dynamic> fields, String key) =>
    liveSyncMapGlitch(
      liveSyncMapGlitch(fields['preference.$key'])['value'],
    )['value'];

Map<String, dynamic> expandSettingEntriesGlitch(Map<String, dynamic> values) {
  final result = {...values};
  for (final space in settingEntrySpacesGlitch) {
    if (!values.containsKey(space.whole)) continue;
    result.remove(space.whole);
    for (final entry in _partGlitch(values[space.whole], space.part).entries) {
      result.putIfAbsent('${space.prefix}${entry.key}', () => entry.value);
    }
  }
  return result;
}

Map<String, dynamic> splitSettingEntriesGlitch(
  Map<String, dynamic> values,
  Map<String, dynamic> before,
) {
  final result = expandSettingEntriesGlitch(values);
  for (final space in settingEntrySpacesGlitch) {
    if (!values.containsKey(space.whole)) continue;
    for (final key in before.keys) {
      if (key.startsWith(space.prefix)) result.putIfAbsent(key, () => null);
    }
  }
  return result;
}

Map<String, dynamic> _serverGlitch(Map<String, dynamic> fields) {
  final server = <String, dynamic>{};
  for (final space in settingEntrySpacesGlitch) {
    final whole = _partGlitch(_fieldGlitch(fields, space.whole), space.part);
    for (final entry in whole.entries) {
      server['${space.prefix}${entry.key}'] = entry.value;
    }
  }
  for (final field in fields.keys) {
    if (!field.startsWith('preference.')) continue;
    final key = field.substring('preference.'.length);
    if (settingEntryGroupGlitch(key) != null) {
      server[key] = _fieldGlitch(fields, key);
    }
  }
  return server;
}

bool _knownGlitch(Map<String, dynamic> before, String key, dynamic value) =>
    value == before[key] && (value != null || before.containsKey(key));

dynamic mergedSettingEntriesGlitch(
  String whole,
  dynamic local,
  Map<String, dynamic> fields,
  Map<String, dynamic> before,
) {
  final server = _serverGlitch(fields);
  Map<String, dynamic> merged(SettingEntrySpaceGlitch space) {
    final next = _partGlitch(local, space.part);
    for (final entry in server.entries) {
      if (!entry.key.startsWith(space.prefix) ||
          !validSettingEntryGlitch(entry.key, entry.value) ||
          _knownGlitch(before, entry.key, entry.value)) {
        continue;
      }
      final id = entry.key.substring(space.prefix.length);
      if (entry.value == null) {
        next.remove(id);
      } else {
        next[id] = entry.value;
      }
    }
    return next;
  }

  final spaces = settingEntrySpacesGlitch.where((s) => s.whole == whole);
  return spaces.first.part.isEmpty
      ? merged(spaces.first)
      : {for (final space in spaces) space.part: merged(space)};
}

Map<String, dynamic> rememberedSettingEntriesGlitch(
  Map<String, dynamic> values,
  Map<String, dynamic> fields,
  Map<String, dynamic> before,
) {
  final server = _serverGlitch(fields);
  final result = {...values};
  for (final key in values.keys) {
    if (settingEntryGroupGlitch(key) == null || values[key] == server[key]) {
      continue;
    }
    if (before.containsKey(key)) {
      result[key] = before[key];
    } else {
      result.remove(key);
    }
  }
  return result;
}

Map<String, dynamic> settingEntriesBeforeGlitch(
  LiveSyncJournalGlitch? journal,
) {
  final row = journal?.getSync('local', 'settings/glitch');
  return row == null
      ? {}
      : expandSettingEntriesGlitch(
          liveSyncMapGlitch(liveSyncMapGlitch(jsonDecode(row.data))['value']),
        );
}

void migrateSettingEntriesGlitch(LiveSyncJournalGlitch journal) {
  final row = journal.getSync('local', 'settings/glitch');
  if (row == null) return;
  final data = liveSyncMapGlitch(jsonDecode(row.data));
  final value = liveSyncMapGlitch(data['value']);
  if (!value.keys.any(wholeSettingEntriesGlitch)) return;
  data['value'] = expandSettingEntriesGlitch(value);
  final tail = data['tail'];
  final pending = tail is String ? journal.getSync('outbox', tail) : null;
  if (pending != null && !pending.sealed) {
    final intent = liveSyncMapGlitch(jsonDecode(pending.data));
    final before = expandSettingEntriesGlitch(
      liveSyncMapGlitch(intent['before']),
    );
    if (intent['before'] != null) intent['before'] = before;
    if (intent['after'] != null) {
      intent['after'] = splitSettingEntriesGlitch(
        liveSyncMapGlitch(intent['after']),
        before,
      );
    }
    data['value'] = splitSettingEntriesGlitch(value, before);
    pending.data = jsonEncode(intent);
    journal.records.putSync(pending);
  }
  row.data = jsonEncode(data);
  journal.records.putSync(row);
}

Iterable<(Source, String)> _installedGlitch(Isar db) sync* {
  for (final source in db.sources.where().isAddedEqualTo(true).findAllSync()) {
    if (source.id != null && source.isLocal != true) {
      yield (source, '$browsePinPrefixGlitch${browseSourceKeyGlitch(source)}');
    }
  }
}

Map<String, dynamic> liveSyncBrowsePinsGlitch(
  Isar db,
  Map<String, dynamic> before,
) {
  final result = <String, dynamic>{};
  var pinned = 0;
  for (final (source, key) in _installedGlitch(db)) {
    if (source.isPinned == true) {
      result[key] = true;
      pinned++;
    } else if (before.containsKey(key)) {
      result[key] = null;
    }
  }
  return pinned > settingEntryLimitGlitch ? {} : result;
}

void applyLiveSyncBrowsePinsGlitch(
  Isar db,
  Map<String, dynamic> fields,
  Map<String, dynamic> before,
) {
  for (final (source, key) in _installedGlitch(db)) {
    if (!fields.containsKey('preference.$key')) continue;
    final value = _fieldGlitch(fields, key);
    if (!validSettingEntryGlitch(key, value) ||
        _knownGlitch(before, key, value)) {
      continue;
    }
    if ((source.isPinned ?? false) != (value == true)) {
      db.sources.putSync(
        source
          ..isPinned = value == true
          ..updatedAt = DateTime.now().millisecondsSinceEpoch,
      );
    }
  }
}
