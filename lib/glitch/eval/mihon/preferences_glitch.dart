import 'dart:convert';

import 'package:mangayomi/eval/model/source_preference.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/source.dart';

import 'package:mangayomi/glitch/utils/extension_secret_glitch.dart';

import 'failure_glitch.dart';
import 'preference_values_glitch.dart';
export 'preference_values_glitch.dart'
    show editedMihonPreferencesGlitch, mergeMihonPreferencesGlitch;

import 'runtime_glitch.dart';
import 'source_glitch.dart';

void restoreMihonPreferencesGlitch(
  Source? saved,
  Source next,
  String? repository,
  List<SourcePreference>? updated,
) {
  if (updated == null ||
      next.sourceCodeLanguage != SourceCodeLanguage.mihon ||
      saved == null ||
      saved.isAdded != true ||
      saved.preferenceList == null ||
      saved.sourceCodeLanguage != SourceCodeLanguage.mihon ||
      saved.itemType != next.itemType ||
      saved.lang != next.lang ||
      mihonIdGlitch(saved) == null ||
      mihonIdGlitch(saved) != mihonIdGlitch(next) ||
      saved.repo?.jsonUrl != repository) {
    return;
  }
  final same = saved.sourceCode == next.sourceCode;
  if (!same && (repository == null || repository.isEmpty)) return;
  final current = (jsonDecode(saved.preferenceList!) as List)
      .map((row) => SourcePreference.fromJson(row))
      .where(
        (field) =>
            same ||
            (field.editTextPreference == null &&
                !privateExtensionKeyGlitch.hasMatch(field.key ?? '')),
      )
      .toList();
  mergeMihonPreferencesGlitch(current, updated);
}

Future<Object?> editMihonTextGlitch(
  Source source,
  List<SourcePreference> current,
  SourcePreference entry,
  String value,
) async {
  final runtime = MihonRuntimeGlitch();
  try {
    final result = await runtime.call(source, {
      'method': 'changeTextPreference',
      'preferences': current,
      'key': entry.key,
      'value': value,
    });
    if (result['accepted'] != true) throw StateError('Setting rejected');
    if (result['refresh'] != true) {
      return result['jobFailed'] == true
          ? MihonFailureGlitch.fromRuntime(result['jobFailure'])
          : null;
    }
    final rows = await runtime.call(source, {
      'method': source.itemType == ItemType.anime
          ? 'preferencesAnime'
          : 'preferencesManga',
      'preferences': editedMihonPreferencesGlitch(current, entry.key, value),
    }) as List;
    final updated = mergeMihonPreferencesGlitch(current, [
      for (final row in rows)
        SourcePreference.fromJson(row)..sourceId = source.id,
    ]);
    final field = updated
        .singleWhere((p) => p.key == entry.key)
        .editTextPreference!;
    field.value = value;
    entry.editTextPreference = field;
    source.preferenceList = jsonEncode(updated);
    refreshedMihonPreferencesGlitch[source] = updated;
    current
      ..clear()
      ..addAll(updated);
    return null;
  } finally {
    runtime.dispose();
  }
}
