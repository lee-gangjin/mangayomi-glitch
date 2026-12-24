import 'package:mangayomi/glitch/utils/extension_secret_glitch.dart';
import 'package:mangayomi/glitch/eval/mihon/source_glitch.dart';
import 'package:mangayomi/glitch/services/extension_repositories_glitch.dart';

import 'dart:convert';

import 'package:collection/collection.dart';
import 'package:crypto/crypto.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/eval/model/source_preference.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/services/get_source_preference.dart';
import 'package:mangayomi/glitch/repositories/live_sync_journal_glitch.dart';

String extensionPreferenceSourceGlitch(Source source) => jsonEncode([
  source.sourceCodeLanguage.name,
  repoIdentityGlitch(source.repo?.jsonUrl) ?? 'builtin',
  '${catalogIdGlitch(source)}',
  source.lang ?? '',
  source.itemType.name,
]);

String extensionPreferenceKeyGlitch(String source, String key) =>
    'extension.${sha256.convert(utf8.encode(jsonEncode([source, key])))}';

Map<String, dynamic>? extensionPreferenceValueGlitch(SourcePreference p) {
  if (p.editTextPreference != null ||
      privateExtensionKeyGlitch.hasMatch(p.key ?? '')) {
    return null;
  }
  if (p.checkBoxPreference case final v?) {
    return {'type': 'check', 'value': v.value};
  }
  if (p.switchPreferenceCompat case final v?) {
    return {'type': 'switch', 'value': v.value};
  }
  if (p.multiSelectListPreference case final v?) {
    final values = v.values ?? <String>[];
    if (values.any(
      (value) => !(v.entryValues ?? const <String>[]).contains(value),
    )) {
      return null;
    }
    return {'type': 'multi', 'value': values};
  }
  if (p.listPreference case final v?) {
    final index = v.valueIndex;
    if (index != null && index >= 0 && index < (v.entryValues?.length ?? 0)) {
      return {'type': 'list', 'value': v.entryValues![index]};
    }
  }
  return null;
}

bool validExtensionPreferenceGlitch(String key, dynamic value) {
  bool text(dynamic v, int max) =>
      v is String && utf8.encode(v).length <= max && !v.contains('\x00');
  if (value is! Map ||
      value.length != 4 ||
      !text(value['source'], 4096) ||
      !text(value['key'], 512) ||
      (value['key'] as String).isEmpty ||
      privateExtensionKeyGlitch.hasMatch(value['key'] as String)) {
    return false;
  }
  try {
    final source = jsonDecode(value['source'] as String);
    if (source is! List ||
        source.length != 5 ||
        (source[1] is String && privateRepoGlitch(source[1])) ||
        source.any((v) => v is! String)) {
      return false;
    }
  } catch (_) {
    return false;
  }
  if (key != extensionPreferenceKeyGlitch(value['source'], value['key'])) {
    return false;
  }
  final v = value['value'];
  return switch (value['type']) {
    'check' || 'switch' => v is bool,
    'list' => text(v, 16384),
    'multi' => v is List && v.length <= 100 && v.every((s) => text(s, 1024)),
    _ => false,
  };
}

Map<String, dynamic> liveSyncExtensionPreferencesGlitch(Isar db) {
  final sources = {
    for (final s in db.sources.where().isAddedEqualTo(true).findAllSync())
      s.id: s,
  };
  final result = <String, dynamic>{};
  final seen = <(int?, String?)>{};
  for (final p in db.sourcePreferences.where().findAllSync()) {
    if (!seen.add((p.sourceId, p.key))) continue;
    final source = sources[p.sourceId];
    final value = extensionPreferenceValueGlitch(p);
    if (source == null ||
        source.isAdded != true ||
        p.key == null ||
        value == null) {
      continue;
    }
    final identity = extensionPreferenceSourceGlitch(source);
    final key = extensionPreferenceKeyGlitch(identity, p.key!);
    final wire = {'source': identity, 'key': p.key, ...value};
    if (validExtensionPreferenceGlitch(key, wire)) result[key] = wire;
  }
  return result;
}

bool applyExtensionPreferenceGlitch(
  SourcePreference p,
  Map<String, dynamic> wire,
) {
  final current = extensionPreferenceValueGlitch(p);
  if (current == null || current['type'] != wire['type']) return false;
  final value = wire['value'];
  if (p.checkBoxPreference != null) p.checkBoxPreference!.value = value as bool;
  if (p.switchPreferenceCompat != null) {
    p.switchPreferenceCompat!.value = value as bool;
  }
  if (p.listPreference case final list?) {
    final index = list.entryValues?.indexOf(value as String) ?? -1;
    if (index < 0) return false;
    list.valueIndex = index;
  }
  if (p.multiSelectListPreference case final multi?) {
    final values = (value as List).cast<String>();
    if (values.any((v) => !(multi.entryValues ?? []).contains(v))) return false;
    multi.values = values;
  }
  return true;
}

Set<int> applyLiveSyncExtensionPreferencesGlitch(
  Isar db,
  Map<String, dynamic> values, {
  Map<String, dynamic>? pending,
}) {
  final sources = {
    for (final s in db.sources.where().isAddedEqualTo(true).findAllSync())
      extensionPreferenceSourceGlitch(s): s,
  };
  final definitions = <String, List<SourcePreference>>{};
  final changedSources = <int>{};
  for (final entry in values.entries) {
    if (!validExtensionPreferenceGlitch(entry.key, entry.value)) continue;
    final wire = Map<String, dynamic>.from(entry.value as Map);
    final source = sources[wire['source']];
    if (source == null || source.isAdded != true) {
      pending?[entry.key] = wire;
      continue;
    }
    final existing = db.sourcePreferences
        .filter()
        .sourceIdEqualTo(source.id)
        .keyEqualTo(wire['key'] as String)
        .findFirstSync();
    final p =
        existing ??
        definitions
            .putIfAbsent(wire['source'] as String, () {
              try {
                return getSourcePreference(source: source);
              } catch (_) {
                return <SourcePreference>[];
              }
            })
            .firstWhereOrNull((p) => p.key == wire['key']);
    if (p == null) {
      pending?[entry.key] = wire;
      continue;
    }
    final before = extensionPreferenceValueGlitch(p);
    if (!applyExtensionPreferenceGlitch(p, wire)) {
      pending?[entry.key] = wire;
      continue;
    }
    if (existing != null &&
        const DeepCollectionEquality().equals(
          before,
          extensionPreferenceValueGlitch(p),
        )) {
      continue;
    }
    changedSources.add(source.id!);
    p.sourceId = source.id;
    if (existing == null) p.id = Isar.autoIncrement;
    db.sourcePreferences.putSync(p);
    if (source.preferenceList != null &&
        (source.sourceCodeLanguage == SourceCodeLanguage.mihon ||
            source.sourceCodeLanguage == SourceCodeLanguage.aidoku)) {
      final embedded = (jsonDecode(source.preferenceList!) as List).cast<Map>();
      final index = embedded.indexWhere((v) => v['key'] == p.key);
      if (index >= 0) {
        embedded[index] = p.toJson();
        source.preferenceList = jsonEncode(embedded);
        db.sources.putSync(source);
      }
    }
    if (source.sourceCodeLanguage == SourceCodeLanguage.lnreader) {
      final stringValue =
          db.sourcePreferenceStringValues
              .filter()
              .sourceIdEqualTo(source.id)
              .keyEqualTo(p.key)
              .findFirstSync() ??
          SourcePreferenceStringValue(sourceId: source.id, key: p.key);
      stringValue.value = wire['value'] is String
          ? wire['value'] as String
          : jsonEncode(wire['value']);
      db.sourcePreferenceStringValues.putSync(stringValue);
    }
  }
  return changedSources;
}

Set<int> applyDeferredExtensionPreferencesGlitch(
  LiveSyncJournalGlitch journal,
  Map<String, dynamic> incoming,
) {
  final row = journal.getSync('control', 'extension_preferences');
  final values = <String, dynamic>{
    if (row != null) ...jsonDecode(row.data) as Map<String, dynamic>,
    ...incoming,
  };
  if (values.isEmpty) return {};
  final pending = <String, dynamic>{};
  final changed = applyLiveSyncExtensionPreferencesGlitch(
    journal.db,
    values,
    pending: pending,
  );
  if (pending.isEmpty) {
    if (row != null) journal.records.deleteSync(row.id);
  } else if (jsonEncode(pending) != row?.data) {
    journal.records.putSync(
      journal.row('control', 'extension_preferences', pending),
    );
  }
  return changed;
}
