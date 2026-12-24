import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/eval/model/source_preference.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/repositories/db.dart';
import 'package:mangayomi/repositories/source_preference_repository.dart';
import 'package:mangayomi/glitch/eval/mihon/preference_values_glitch.dart';

void main() {
  for (final language in [
    SourceCodeLanguage.mihon,
    SourceCodeLanguage.aidoku,
  ]) {
    test('separate snapshots preserve both fields: ${language.name}', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      await Isar.initializeIsarCore(download: false);
      final dir = Directory.systemTemp.createTempSync('preference-save-');
      isar = await Isar.open(
        [
          SourceSchema,
          SourcePreferenceSchema,
          SourcePreferenceStringValueSchema,
        ],
        directory: dir.path,
        name: 'preference-save',
      );
      addTearDown(() async {
        await isar.close(deleteFromDisk: true);
        dir.deleteSync(recursive: true);
      });
      SourcePreference field(String key, String value) => SourcePreference(
        key: key,
        editTextPreference: EditTextPreference(value: value),
      );
      final source = Source(id: 452)
        ..sourceCodeLanguage = language
        ..preferenceList = jsonEncode([
          field('host_url', 'https://a.invalid'),
          field('username', 'synthetic-a'),
        ]);
      await isar.writeTxn(() => isar.sources.put(source));
      final first = isar.sources.getSync(452)!;
      final second = isar.sources.getSync(452)!;
      final other = Source(id: 453)
        ..sourceCodeLanguage = language
        ..preferenceList = source.preferenceList;
      await isar.writeTxn(() => isar.sources.put(other));
      if (language == SourceCodeLanguage.mihon) {
        refreshedMihonPreferencesGlitch[second] = [
          field('host_url', 'https://a.invalid'),
          field('username', 'synthetic-a'),
          SourcePreference(
            key: 'library_pref',
            listPreference: ListPreference(
              entryValues: ['fixture'],
              entries: ['Fixture'],
            ),
          ),
        ];
      }
      await isar.writeTxn(() async {
        final latest = (await isar.sources.get(452))!..name = 'updated name';
        await isar.sources.put(latest);
      });
      await Future.wait([
        sourcePreferenceRepository.save(
          field('host_url', 'https://b.invalid'),
          first,
        ),
        sourcePreferenceRepository.save(
          field('username', 'synthetic-b'),
          second,
        ),
      ]);
      await isar.close();
      isar = await Isar.open(
        [
          SourceSchema,
          SourcePreferenceSchema,
          SourcePreferenceStringValueSchema,
        ],
        directory: dir.path,
        name: 'preference-save',
      );
      expect(isar.sources.getSync(452)!.name, 'updated name');
      expect(isar.sources.getSync(453)!.preferenceList, other.preferenceList);
      expect(
        sourcePreferenceRepository
            .findByKey(452, 'host_url')!
            .editTextPreference!
            .value,
        'https://b.invalid',
      );
      final saved = (jsonDecode(
        isar.sources.getSync(452)!.preferenceList!,
      ) as List).map((row) => SourcePreference.fromJson(row));
      expect(
        saved.singleWhere((p) => p.key == 'host_url').editTextPreference!.value,
        'https://b.invalid',
      );
      expect(
        saved.singleWhere((p) => p.key == 'username').editTextPreference!.value,
        'synthetic-b',
      );
      if (language == SourceCodeLanguage.mihon) {
        expect(
          saved
              .singleWhere((p) => p.key == 'library_pref')
              .listPreference!
              .entryValues,
          ['fixture'],
        );
        expect(refreshedMihonPreferencesGlitch[second], isNull);
      }
      await isar.writeTxn(() => isar.sources.delete(452));
      await sourcePreferenceRepository.save(
        field('host_url', 'https://c.invalid'),
        first,
      );
      expect(isar.sources.getSync(452), isNull);
      expect(
        sourcePreferenceRepository
            .findByKey(452, 'host_url')!
            .editTextPreference!
            .value,
        'https://b.invalid',
      );
    });
  }
}
