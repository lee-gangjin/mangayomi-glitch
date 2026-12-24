import 'dart:async';
import 'dart:convert';

import 'package:isar_community/isar.dart';
import 'package:mangayomi/eval/model/source_preference.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/glitch/eval/mihon/preference_values_glitch.dart';
import 'package:mangayomi/repositories/db_write_queue.dart';
import 'package:mangayomi/utils/error_toast.dart';

List<SourcePreference>? takeRefreshedPreferencesGlitch(Source source) {
  final refreshed = refreshedMihonPreferencesGlitch[source];
  refreshedMihonPreferencesGlitch[source] = null;
  return refreshed;
}

extension SourcePreferenceRowsGlitch on Isar {
  Future<bool> saveEmbeddedPreferenceGlitch(
    Source source,
    SourcePreference preference,
    List<SourcePreference>? refreshed,
  ) async {
    final latest = source.id == null ? null : await sources.get(source.id!);
    if (latest == null ||
        latest.sourceCodeLanguage != source.sourceCodeLanguage ||
        latest.sourceCode != source.sourceCode ||
        latest.originApprovalGlitch != source.originApprovalGlitch) {
      return false;
    }
    if (latest.sourceCodeLanguage != SourceCodeLanguage.mihon &&
        latest.sourceCodeLanguage != SourceCodeLanguage.aidoku) {
      return true;
    }
    if (latest.preferenceList == null) return true;
    var prefs = (jsonDecode(latest.preferenceList!) as List)
        .map((row) => SourcePreference.fromJson(row))
        .toList();
    if (refreshed != null) {
      prefs = mergeMihonPreferencesGlitch(prefs, refreshed);
    }
    final index = prefs.indexWhere((p) => p.key == preference.key);
    if (index == -1) return true;
    if (preference.key == 'host_url' &&
        prefs[index].editTextPreference?.value !=
            preference.editTextPreference?.value) {
      latest.originApprovalGlitch = null;
      source.originApprovalGlitch = null;
    }
    prefs[index] = SourcePreference.fromJson(preference.toJson())..id = null;
    latest.preferenceList = jsonEncode(prefs);
    await sources.put(latest);
    source.preferenceList = latest.preferenceList;
    return true;
  }

  QueryBuilder<SourcePreference, SourcePreference, QAfterFilterCondition>
  _matching(int? source, String? key) =>
      sourcePreferences.filter().sourceIdEqualTo(source).keyEqualTo(key);

  SourcePreference? preferenceGlitch(int? source, String? key) {
    final rows = _matching(source, key).limit(2).findAllSync();
    if (rows.length > 1 && source != null && key != null) {
      unawaited(
        dbWriteQueue
            .run<void>(() async {
              if (!isOpen) return;
              await writeTxn(() async {
                await consolidatePreferenceGlitch(source, key);
              });
            })
            .catchError((Object error, StackTrace stack) {
              recordError(
                error,
                stack: stack,
                source: 'source_preference_repository',
              );
            }),
      );
    }
    return rows.firstOrNull;
  }

  Future<SourcePreference?> consolidatePreferenceGlitch(
    int? source,
    String? key,
  ) async {
    if (source == null || key == null) return null;
    final rows = await _matching(source, key).findAll();
    if (rows.length > 1) {
      await sourcePreferences.deleteAll(
        rows.skip(1).map((p) => p.id!).toList(),
      );
    }
    return rows.firstOrNull;
  }
}
