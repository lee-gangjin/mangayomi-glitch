import 'package:mangayomi/eval/javascript/service.dart';
import 'package:mangayomi/repositories/db.dart' as app;

import 'dart:io';
import 'dart:convert';

import 'package:mangayomi/models/live_sync_record_glitch.dart';
import 'package:mangayomi/repositories/live_sync_journal_glitch.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/eval/model/source_preference.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/services/live_sync/extension_preferences_glitch.dart';

void main() {
  test(
    'list choices use values, preserve definitions and reject unknown entries',
    () {
      final p = SourcePreference(
        key: 'quality',
        listPreference: ListPreference(
          title: 'Quality',
          entryValues: ['low', 'high'],
          valueIndex: 0,
        ),
      );
      expect(
        applyExtensionPreferenceGlitch(p, {'type': 'list', 'value': 'high'}),
        isTrue,
      );
      expect(p.listPreference!.valueIndex, 1);
      expect(p.listPreference!.title, 'Quality');
      expect(
        applyExtensionPreferenceGlitch(p, {'type': 'list', 'value': 'unknown'}),
        isFalse,
      );
      expect(p.listPreference!.valueIndex, 1);
    },
  );
  test('settings arriving before installation survive restart and reach the JS engine', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await Isar.initializeIsarCore(download: false);
    final root = Directory.systemTemp.createTempSync('live_sync_engine');
    final schemas = [
      SourceSchema,
      SourcePreferenceSchema,
      SourcePreferenceStringValueSchema,
      LiveSyncRecordGlitchSchema,
    ];
    var db = await Isar.open(schemas, directory: root.path, name: 'engine');
    addTearDown(() async {
      await db.close(deleteFromDisk: true);
      root.deleteSync(recursive: true);
    });
    final source =
        Source(
            id: 891,
            name: 'Synthetic',
            lang: 'ko',
            isAdded: true,
            repo: Repo(jsonUrl: 'https://synthetic.invalid/index.json'),
          )
          ..sourceCodeLanguage = SourceCodeLanguage.javascript
          ..sourceCode = '''
      class DefaultExtension extends MProvider {
        getSourcePreferences() { return [{key:"quality", listPreference:{title:"Quality", entries:["Low","High"], entryValues:["low","high"], valueIndex:0}}]; }
        getHeaders() { return {"x-choice":new SharedPreferences().get("quality")}; }
      }
      ''';
    final identity = extensionPreferenceSourceGlitch(source);
    final key = extensionPreferenceKeyGlitch(identity, 'quality');
    var journal = LiveSyncJournalGlitch(db, 'synthetic');
    db.writeTxnSync(
      () => applyDeferredExtensionPreferencesGlitch(journal, {
        key: {
          'source': identity,
          'key': 'quality',
          'type': 'list',
          'value': 'high',
        },
      }),
    );
    expect(journal.getSync('control', 'extension_preferences'), isNotNull);
    await db.close();
    db = await Isar.open(schemas, directory: root.path, name: 'engine');
    app.isar = db;
    journal = LiveSyncJournalGlitch(db, 'synthetic');
    expect(journal.getSync('control', 'extension_preferences'), isNotNull);
    db.writeTxnSync(() => db.sources.putSync(source));
    var engine = JsExtensionService(source);
    try {
      final definitions = engine.getSourcePreferences();
      db.writeTxnSync(() {
        db.sourcePreferences.putAllSync(definitions);
        expect(applyDeferredExtensionPreferencesGlitch(journal, {}), {
          source.id,
        });
      });
      expect(engine.getHeaders(), {'x-choice': 'high'});
      expect(journal.getSync('control', 'extension_preferences'), isNull);
    } finally {
      engine.dispose();
    }
    await db.close();
    db = await Isar.open(schemas, directory: root.path, name: 'engine');
    app.isar = db;
    engine = JsExtensionService(db.sources.getSync(source.id!)!);
    try {
      expect(engine.getHeaders(), {'x-choice': 'high'});
    } finally {
      engine.dispose();
    }
    await Future<void>.delayed(Duration.zero);
  });

  test('registered values round trip and isolate repositories', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final overrides = HttpOverrides.current;
    HttpOverrides.global = null;
    try {
      await Isar.initializeIsarCore(download: true);
    } finally {
      HttpOverrides.global = overrides;
    }
    final root = Directory.systemTemp.createTempSync('extension_sync');
    final db = await Isar.open(
      [
        SourceSchema,
        SourcePreferenceSchema,
        SourcePreferenceStringValueSchema,
        LiveSyncRecordGlitchSchema,
      ],
      directory: root.path,
      name: 'prefs',
    );
    addTearDown(() async {
      await db.close();
      root.deleteSync(recursive: true);
    });
    final source = Source(
      id: 9,
      isAdded: true,
      lang: 'ko',
      itemType: ItemType.manga,
      repo: Repo(jsonUrl: 'https://repo/a'),
    )..sourceCodeLanguage = SourceCodeLanguage.javascript;
    final p = SourcePreference(
      sourceId: 9,
      key: 'quality',
      listPreference: ListPreference(
        entryValues: [
          'saved',
          'local',
          'other repo',
          'latest',
          'edited after restore',
        ],
        valueIndex: 0,
      ),
    );
    db.writeTxnSync(() {
      db.sources.putSync(source);
      db.sourcePreferences.putSync(p);
      db.sourcePreferences.putSync(
        SourcePreference(
          sourceId: 9,
          key: 'token',
          editTextPreference: EditTextPreference(
            title: 'Token',
            value: 'fixture-only',
          ),
        ),
      );
      db.sourcePreferences.putSync(
        SourcePreference(
          sourceId: 9,
          key: 'note',
          editTextPreference: EditTextPreference(value: 'fixture-only'),
        ),
      );
      db.sourcePreferences.putSync(
        SourcePreference(
          sourceId: 9,
          key: 'apiKey',
          listPreference: ListPreference(
            valueIndex: 0,
            entryValues: ['fixture-only'],
          ),
        ),
      );
    });
    final wire = liveSyncExtensionPreferencesGlitch(db);
    expect(wire, hasLength(1));
    expect(jsonEncode(wire), isNot(contains('fixture-only')));
    final identity = extensionPreferenceSourceGlitch(source);
    for (final name in ['token', 'api_key', 'note']) {
      expect(
        validExtensionPreferenceGlitch(
          extensionPreferenceKeyGlitch(identity, name),
          {
            'source': identity,
            'key': name,
            'type': name == 'note' ? 'text' : 'list',
            'value': 'fixture-only',
          },
        ),
        isFalse,
      );
    }
    final key = wire.keys.single;
    expect(validExtensionPreferenceGlitch(key, wire[key]), isTrue);
    expect(
      validExtensionPreferenceGlitch(key, {...wire[key], 'type': 'unknown'}),
      isFalse,
    );
    db.writeTxnSync(() {
      db.sourcePreferences.putSync(p..listPreference!.valueIndex = 1);
      applyLiveSyncExtensionPreferencesGlitch(db, wire);
    });
    expect(
      extensionPreferenceValueGlitch(
        db.sourcePreferences.getSync(p.id!)!,
      )!['value'],
      'saved',
    );
    db.writeTxnSync(() {
      db.sources.putSync(source..repo = Repo(jsonUrl: 'https://repo/b'));
      db.sourcePreferences.putSync(p..listPreference!.valueIndex = 2);
      applyLiveSyncExtensionPreferencesGlitch(db, wire);
    });
    expect(
      extensionPreferenceValueGlitch(
        db.sourcePreferences.getSync(p.id!)!,
      )!['value'],
      'other repo',
    );

    final journal = LiveSyncJournalGlitch(db, 'test');
    db.writeTxnSync(() {
      db.sources.deleteSync(source.id!);
      final changed = applyDeferredExtensionPreferencesGlitch(journal, wire);
      expect(changed, isEmpty);
    });
    expect(journal.getSync('control', 'extension_preferences'), isNotNull);
    final newer = <String, dynamic>{
      key: {...wire[key], 'value': 'latest'},
    };
    db.writeTxnSync(
      () => applyDeferredExtensionPreferencesGlitch(journal, newer),
    );
    expect(
      jsonDecode(
        journal.getSync('control', 'extension_preferences')!.data,
      )[key]['value'],
      'latest',
    );
    db.writeTxnSync(() {
      db.sources.putSync(
        source
          ..repo = Repo(jsonUrl: 'https://repo/a')
          ..isAdded = false,
      );
      expect(applyDeferredExtensionPreferencesGlitch(journal, {}), isEmpty);
    });
    expect(journal.getSync('control', 'extension_preferences'), isNotNull);
    expect(liveSyncExtensionPreferencesGlitch(db), isEmpty);
    source.isAdded = true;
    db.writeTxnSync(() {
      db.sources.putSync(source..repo = Repo(jsonUrl: 'https://repo/a'));
      expect(applyDeferredExtensionPreferencesGlitch(journal, {}), {source.id});
    });
    expect(
      extensionPreferenceValueGlitch(
        db.sourcePreferences.getSync(p.id!)!,
      )!['value'],
      'latest',
    );
    expect(journal.getSync('control', 'extension_preferences'), isNull);
    db.writeTxnSync(() {
      db.sourcePreferences.putSync(p..listPreference!.valueIndex = 4);
      expect(applyDeferredExtensionPreferencesGlitch(journal, {}), isEmpty);
    });
    expect(
      extensionPreferenceValueGlitch(
        db.sourcePreferences.getSync(p.id!)!,
      )!['value'],
      'edited after restore',
    );
  });
}
