import 'dart:convert';

import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/models/source.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/eval/model/source_preference.dart';
import 'package:mangayomi/glitch/eval/mihon/preferences_glitch.dart';

void main() {
  SourcePreference choice(List<String> options, int? index) => SourcePreference(
    key: 'library',
    listPreference: ListPreference(entryValues: options, valueIndex: index),
  );

  test('the screen is asked again with the accepted text', () {
    final current = [
      SourcePreference(
        key: 'a',
        editTextPreference: EditTextPreference(title: 'A', value: 'old'),
      ),
      SourcePreference(
        key: 'b',
        editTextPreference: EditTextPreference(title: 'B', value: 'kept'),
      ),
    ];
    final asked = editedMihonPreferencesGlitch(current, 'a', 'new');
    expect(asked.map((p) => p.editTextPreference!.value), ['new', 'kept']);
    expect(asked[0].editTextPreference!.title, 'A');
    expect(current[0].editTextPreference!.value, 'old');
    expect(asked[1], same(current[1]));
  });

  test('server choices retain their value when reordered', () {
    final old = choice(['a', 'b'], 1);
    final updated = mergeMihonPreferencesGlitch(
      [old],
      [
        choice(['b', 'a'], null),
      ],
    );
    expect(updated.single.listPreference!.valueIndex, 0);
    final removed = mergeMihonPreferencesGlitch(
      [old],
      [
        choice(['a'], 0),
      ],
    );
    expect(removed.single.listPreference!.valueIndex, isNull);
    expect(old.listPreference!.valueIndex, 1);
  });

  test('new choices stay unset and explicit empty edits remain empty', () {
    final edited = SourcePreference(
      key: 'address',
      editTextPreference: EditTextPreference(value: ''),
    );
    final updated = mergeMihonPreferencesGlitch(
      [edited],
      [
        choice(['a'], null),
        SourcePreference(
          key: 'address',
          editTextPreference: EditTextPreference(value: 'default'),
        ),
      ],
    );
    expect(updated.first.listPreference!.valueIndex, isNull);
    expect(updated.last.editTextPreference!.value, '');
  });

  test('reinstall preserves edits only for the same source and APK', () {
    Source installed() => Source()
      ..sourceCodeLanguage = SourceCodeLanguage.mihon
      ..repo = Repo(jsonUrl: 'https://example.org/index.pb')
      ..additionalParams = 'mihon-id:8925551562887732093'
      ..sourceCode = 'first'
      ..itemType = ItemType.anime
      ..lang = 'all'
      ..isAdded = true;
    SourcePreference text(String value) => SourcePreference(
      key: 'host_url',
      editTextPreference: EditTextPreference(value: value),
    );
    final saved = installed()
      ..preferenceList = jsonEncode([
        text(''),
        choice(['a', 'b'], 0),
      ]);
    List<SourcePreference> restore(Source next, {String? repo}) {
      final fields = [
        text('default'),
        choice(['b', 'a'], 0),
      ];
      restoreMihonPreferencesGlitch(
        saved,
        next,
        repo ?? next.repo!.jsonUrl,
        fields,
      );
      return fields;
    }

    final restored = restore(installed());
    expect(restored.first.editTextPreference!.value, '');
    expect(restored.last.listPreference!.valueIndex, 1);
    final changed = restore(installed()..sourceCode = 'second');
    expect(changed.first.editTextPreference!.value, 'default');
    expect(changed.last.listPreference!.valueIndex, 1);
    for (final other in [
      installed()..sourceCodeLanguage = SourceCodeLanguage.dart,
      installed()..lang = 'ko',
      installed()..additionalParams = 'mihon-id:8925551562887732094',
      installed()..itemType = ItemType.manga,
      installed()..repo = Repo(jsonUrl: 'https://other.invalid'),
    ]) {
      final fields = restore(other);
      expect(fields.first.editTextPreference!.value, 'default');
      expect(fields.last.listPreference!.valueIndex, 0);
    }
  });
}
