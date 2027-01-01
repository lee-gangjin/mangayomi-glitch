import 'package:mangayomi/services/live_sync/unsynced_glitch.dart';

import 'dart:convert';

import 'package:mangayomi/services/live_sync/extension_preferences_glitch.dart';

import 'dart:io';

import 'package:http/io_client.dart';
import 'package:mangayomi/eval/model/source_preference.dart';
import 'package:mangayomi/services/live_sync/apply_glitch.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/models/live_sync_record_glitch.dart';
import 'package:mangayomi/models/sync_chapter_alias_glitch.dart';
import 'package:mangayomi/repositories/live_sync_journal_glitch.dart';
import 'package:mangayomi/services/live_sync/account_glitch.dart';
import 'package:mangayomi/services/live_sync/codec_glitch.dart';
import 'package:mangayomi/services/live_sync/outbox_glitch.dart';
import 'package:mangayomi/services/live_sync/diagnostics_glitch.dart';
import 'package:mangayomi/services/live_sync/protocol_v3_glitch.dart';
import 'package:mangayomi/main.dart' as app;
import 'package:mangayomi/models/category.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/download.dart';
import 'package:mangayomi/models/history.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/models/update.dart';

import 'hitomi_url_glitch.dart';

class _ServerGlitch {
  _ServerGlitch({this.reject, this.canonicalize = false});
  final bool canonicalize;
  final bool Function(List<Map<String, dynamic>> changes)? reject;
  final states = <String, Map<String, dynamic>>{};
  final batches = <List<Map<String, dynamic>>>[];
  final bodies = <String>[];
  var revision = 0;
  var lose = 0;

  Future<Map<String, dynamic>> call(Map<String, dynamic> body) async {
    bodies.add(jsonEncode(body));
    final changes = [
      for (final group in body['groups'] as List)
        for (final change in group['changes'] as List)
          {...liveSyncMapGlitch(change), 'entity': group['entity']},
    ];
    if (reject?.call(changes) ?? false) {
      throw const LiveSyncErrorGlitch('invalid_batch');
    }
    final seen = <String>{};
    for (final change in changes) {
      expect(
        seen.add('${jsonEncode(change['entity'])}${change['field']}'),
        isTrue,
      );
    }
    batches.add(changes);
    final acks = <Map<String, dynamic>>[];
    final touched = <String, Map<String, dynamic>>{};
    for (final change in changes) {
      if (canonicalize) {
        final entity = liveSyncMapGlitch(change['entity']);
        change['entity'] = {
          ...entity,
          for (final field in ['url', 'work_url'])
            if (entity[field] case final String url)
              field: serverLiveSyncURLGlitch(url),
        };
      }
      final key = jsonEncode(change['entity']);
      final state = states.putIfAbsent(
        key,
        () => {
          'id': 'state-${states.length}',
          'entity': change['entity'],
          'generation': '1',
          'read_generation': '1',
          'lifecycle_revision': '1',
          'deleted': false,
          'fields': <String, dynamic>{},
        },
      );
      state['revision'] = '${++revision}';
      (state['fields'] as Map)[change['field']] = {
        'revision': '$revision',
        'value': change['value'],
      };
      touched[key] = state;
      acks.add({
        'id': change['id'],
        'status': 'accepted',
        'revision': '$revision',
        'state_id': state['id'],
      });
    }
    if (lose > 0) {
      lose--;
      throw const LiveSyncErrorGlitch('network_error');
    }
    return jsonDecode(
      jsonEncode({
        'id': body['id'],
        'sequence': body['sequence'],
        'acks': acks,
        'states': touched.values.toList(),
      }),
    ) as Map<String, dynamic>;
  }
}

void main() {
  late Isar db;
  late Directory directory;
  late LiveSyncJournalGlitch journal;
  const scope = '["https://sync.example","account-a","device-a"]';
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final overrides = HttpOverrides.current;
    HttpOverrides.global = null;
    try {
      await Isar.initializeIsarCore(download: true);
    } finally {
      HttpOverrides.global = overrides;
    }
  });
  setUp(() async {
    directory = Directory.systemTemp.createTempSync('live_sync_outbox');
    db = await Isar.open(
      [
        LiveSyncRecordGlitchSchema,
        MangaSchema,
        ChapterSchema,
        DownloadSchema,
        CategorySchema,
        HistorySchema,
        SettingsSchema,
        SourceSchema,
        UpdateSchema,
        SyncChapterAliasGlitchSchema,
      ],
      directory: directory.path,
      name: 'test',
    );
    app.isar = db;
    journal = LiveSyncJournalGlitch(db, scope);
    LiveSyncJournalGlitch.active[db] = journal;
    db.writeTxnSync(() {
      db.sources.putSync(
        Source(
          id: 1,
          name: 'source',
          lang: 'ko',
          repo: Repo(jsonUrl: 'https://example.com/repo/index.json'),
        ),
      );
    });
  });
  tearDown(() async {
    LiveSyncJournalGlitch.active.remove(db);
    await db.close(deleteFromDisk: true);
    directory.deleteSync(recursive: true);
  });
  Manga work(int n) => Manga(
    source: 'source',
    author: '',
    artist: '',
    genre: [],
    imageUrl: '',
    lang: 'ko',
    link: '/work/$n',
    name: 'work $n',
    status: Status.unknown,
    description: '',
    sourceId: 1,
    favorite: true,
  );
  List<LiveSyncRecordGlitch> rows(String kind) => db.liveSyncRecordGlitchs
      .filter()
      .scopeEqualTo(scope)
      .kindEqualTo(kind)
      .findAllSync();
  LiveSyncSettingsGlitch settings(int count) => LiveSyncSettingsGlitch({
    for (var i = 1; i <= count; i++) 'extension_reading.$i': 'rtl',
  });
  Future<void> drain(LiveSyncOutboxGlitch outbox) async {
    for (var round = 0; round < 40 && await outbox.push(); round++) {}
    expect(rows('outbox'), isEmpty);
  }

  test(
    'large valid extension preferences split by bytes instead of parking',
    () async {
      final identity = jsonEncode([
        'javascript',
        'https://example.com/repo/index.json',
        '1',
        'ko',
        'manga',
      ]);
      final values = <String, dynamic>{};
      for (var i = 0; i < 100; i++) {
        final key = extensionPreferenceKeyGlitch(identity, 'choice-$i');
        final wire = {
          'source': identity,
          'key': 'choice-$i',
          'type': 'list',
          'value': List.filled(12000, 'x').join(),
        };
        expect(validExtensionPreferenceGlitch(key, wire), true);
        values[key] = wire;
      }
      db.writeTxnSync(
        () => journal.captureSync(LiveSyncSettingsGlitch(values)),
      );
      final server = _ServerGlitch()..lose = 1;
      var outbox = LiveSyncOutboxGlitch(journal, server.call);
      await expectLater(outbox.push(), throwsA(isA<LiveSyncErrorGlitch>()));
      outbox = LiveSyncOutboxGlitch(journal, server.call);
      expect(await outbox.push(), true);
      expect(server.bodies[1], server.bodies[0]);
      await drain(outbox);
      expect(rows('conflict'), isEmpty);
      expect(server.bodies.length, greaterThan(1));
      expect(server.batches.skip(1).expand((batch) => batch).length, 100);
      for (final body in server.bodies) {
        expect(utf8.encode(body).length, lessThan(1024 * 1024));
      }
    },
  );

  test(
    'legacy parked settings require retry and then split without editing',
    () async {
      final identity = jsonEncode([
        'javascript',
        'https://example.com/repo/index.json',
        '1',
        'ko',
        'manga',
      ]);
      final values = <String, dynamic>{};
      for (var i = 0; i < 100; i++) {
        final key = extensionPreferenceKeyGlitch(identity, 'choice-$i');
        final wire = {
          'source': identity,
          'key': 'choice-$i',
          'type': 'list',
          'value': List.filled(12000, 'x').join(),
        };
        expect(validExtensionPreferenceGlitch(key, wire), true);
        values[key] = wire;
      }
      final settings = LiveSyncSettingsGlitch(values);
      db.writeTxnSync(() {
        journal.captureSync(settings);
        final original = rows('outbox').single;
        journal.records.putSync(
          journal.row('conflict', original.key, {
            'local': original.entity,
            'event': jsonDecode(original.data),
            'reason': 'local_change_too_large',
            'at': DateTime.now().millisecondsSinceEpoch,
          }),
        );
        journal.records.deleteSync(original.id);
      });
      final server = _ServerGlitch();
      expect(await LiveSyncOutboxGlitch(journal, server.call).push(), false);
      expect(server.bodies, isEmpty);
      expect(rows('conflict'), hasLength(1));
      db.writeTxnSync(
        () => liveSyncRetryRowGlitch(
          journal,
          rows('conflict').single,
          {},
          (_) => settings,
        ),
      );
      await drain(LiveSyncOutboxGlitch(journal, server.call));
      expect(rows('conflict'), isEmpty);
      expect(server.batches.expand((batch) => batch), hasLength(100));
    },
  );

  const extensionServer = String.fromEnvironment(
    'LIVE_SYNC_EXTENSION_TEST_URL',
  );
  test(
    'large extension preferences round trip against isolated server',
    () async {
      final overrides = HttpOverrides.current;
      HttpOverrides.global = null;
      final client = IOClient();
      final api = LiveSyncApiGlitch(client);
      const password = 'synthetic-extension-test-password';
      final email =
          'extension-${DateTime.now().microsecondsSinceEpoch}@example.com';
      await api.request(
        extensionServer,
        'register',
        body: {'email': email, 'password': password},
      );
      final sessions = <LiveSyncSessionGlitch>[];
      for (final name in ['a', 'b']) {
        sessions.add(
          LiveSyncSessionGlitch(
            extensionServer,
            await api.request(
              extensionServer,
              'login',
              body: {'email': email, 'password': password, 'device_name': name},
            ),
          ),
        );
      }
      final peerDir = Directory('${directory.path}/peer')..createSync();
      final peer = await Isar.open(
        [
          SourceSchema,
          SourcePreferenceSchema,
          SourcePreferenceStringValueSchema,
          LiveSyncRecordGlitchSchema,
        ],
        directory: peerDir.path,
        name: 'peer',
      );
      addTearDown(() async {
        await api.request(
          extensionServer,
          'account',
          method: 'DELETE',
          token: sessions.first.accessToken,
          body: {'password': password},
        );
        client.close();
        await peer.close(deleteFromDisk: true);
        HttpOverrides.global = overrides;
      });
      final source = Source(
        id: 1,
        lang: 'ko',
        isAdded: true,
        repo: Repo(jsonUrl: 'https://example.com/repo/index.json'),
      )..sourceCodeLanguage = SourceCodeLanguage.javascript;
      final identity = extensionPreferenceSourceGlitch(source);
      final values = <String, dynamic>{};
      peer.writeTxnSync(() {
        peer.sources.putSync(source);
        for (var i = 0; i < 100; i++) {
          final key = extensionPreferenceKeyGlitch(identity, 'choice-$i');
          final value = List.filled(12000, 'x').join();
          values[key] = {
            'source': identity,
            'key': 'choice-$i',
            'type': 'list',
            'value': value,
          };
          peer.sourcePreferences.putSync(
            SourcePreference(
              sourceId: 1,
              key: 'choice-$i',
              listPreference: ListPreference(
                entryValues: [value, 'peer-reverse'],
                valueIndex: 1,
              ),
            ),
          );
        }
      });
      final initial = await api.request(
        extensionServer,
        'snapshot',
        protocol: 3,
        token: sessions[0].accessToken,
        body: {},
      );
      db.writeTxnSync(
        () => journal.records.putAllSync([
          journal.row('control', 'cursor', initial['cursor']),
          journal.row('control', 'library_epoch', initial['library_epoch']),
          journal.row('control', 'batch_sequence_v3', initial['sequence']),
        ]),
      );
      db.writeTxnSync(
        () => journal.captureSync(LiveSyncSettingsGlitch(values)),
      );
      final bodies = <String>[];
      var lose = true;
      Future<Map<String, dynamic>> send(Map<String, dynamic> body) async {
        bodies.add(jsonEncode(body));
        final response = await api.request(
          extensionServer,
          'push',
          protocol: 3,
          token: sessions[0].accessToken,
          body: body,
        );
        if (lose) {
          lose = false;
          throw const LiveSyncErrorGlitch('network_error');
        }
        return response;
      }

      await expectLater(
        LiveSyncOutboxGlitch(journal, send).push(),
        throwsA(isA<LiveSyncErrorGlitch>()),
      );
      await drain(LiveSyncOutboxGlitch(journal, send));
      expect(bodies[0], bodies[1]);
      expect(rows('conflict'), isEmpty);
      expect(bodies.length, 3);
      final snapshot = await api.request(
        extensionServer,
        'snapshot',
        protocol: 3,
        token: sessions[1].accessToken,
        body: {},
      );
      final state = Map<String, dynamic>.from(
        (snapshot['items'] as List).singleWhere(
          (s) => s['entity']['kind'] == 'settings',
        ),
      );
      final received = {
        for (final e in (state['fields'] as Map).entries)
          (e.key as String).substring('preference.'.length):
              e.value['value']['value'],
      };
      expect(received, values);
      peer.writeTxnSync(
        () => applyLiveSyncExtensionPreferencesGlitch(
          peer,
          Map<String, dynamic>.from(received),
        ),
      );
      expect(
        peer.sourcePreferences.where().findAllSync().every(
          (p) => p.listPreference!.valueIndex == 0,
        ),
        true,
      );
      final peerJournal = LiveSyncJournalGlitch(peer, sessions[1].scope);
      peer.writeTxnSync(() {
        final apply = LiveSyncApplyGlitch(peerJournal);
        apply.remember(
          LiveSyncSettingsGlitch(Map<String, dynamic>.from(received)),
        );
        peerJournal.records.putAllSync([
          peerJournal.row('remote', 'settings/glitch', state),
          peerJournal.row('server', 'settings/glitch', state),
          peerJournal.row('control', 'cursor', snapshot['cursor']),
          peerJournal.row(
            'control',
            'library_epoch',
            snapshot['library_epoch'],
          ),
          peerJournal.row('control', 'batch_sequence_v3', snapshot['sequence']),
        ]);
        final preference = peer.sourcePreferences.where().findFirstSync()!;
        preference.listPreference!.valueIndex = 1;
        peer.sourcePreferences.putSync(preference);
        peerJournal.captureSync(
          LiveSyncSettingsGlitch(liveSyncExtensionPreferencesGlitch(peer)),
        );
      });
      final peerOutbox = LiveSyncOutboxGlitch(
        peerJournal,
        (body) => api.request(
          extensionServer,
          'push',
          protocol: 3,
          token: sessions[1].accessToken,
          body: body,
        ),
      );
      expect(await peerOutbox.push(), true);
      final pulled = await api.request(
        extensionServer,
        'pull',
        protocol: 3,
        token: sessions[0].accessToken,
        body: {'cursor': snapshot['cursor']},
      );
      final fields = ((pulled['changes'] as List).single['fields'] as Map);
      expect(
        fields.values.where(
          (field) =>
              field['value']['value'] is Map &&
              field['value']['value']['value'] == 'peer-reverse',
        ),
        hasLength(1),
      );
    },
    skip: extensionServer.isEmpty,
  );

  test('existing Hitomi duplicates push and share remote state without local merging', () async {
    final raw = work(1)..link = hitomiRawGlitch;
    final escaped = work(2)..link = hitomiProvidedGlitch;
    db.writeTxnSync(() {
      db.mangas.putAllSync([raw, escaped]);
      journal.captureSync(db.sources.getSync(1)!);
      journal.captureSync(raw);
      journal.captureSync(escaped);
    });
    final server = _ServerGlitch(canonicalize: true);
    await drain(LiveSyncOutboxGlitch(journal, server.call));
    expect(server.states, hasLength(1));
    expect(rows('conflict'), isEmpty);
    final rawState = jsonDecode(
      journal.getSync('server', 'work/${raw.id}')!.data,
    );
    final escapedState = jsonDecode(
      journal.getSync('server', 'work/${escaped.id}')!.data,
    );
    expect(rawState['id'], escapedState['id']);
    expect(
      rawState['entity']['url'],
      serverLiveSyncURLGlitch(hitomiProvidedGlitch),
    );
    expect(db.mangas.countSync(), 2);
    expect(db.mangas.getSync(raw.id!)!.link, hitomiRawGlitch);
    expect(db.mangas.getSync(escaped.id!)!.link, hitomiProvidedGlitch);
  });

  test(
    'one settings row over the server limit goes out in consecutive batches',
    () async {
      final logs = <String>[];
      final sink = LiveSyncDiagnosticsGlitch.sink;
      LiveSyncDiagnosticsGlitch.sink = logs.add;
      addTearDown(() => LiveSyncDiagnosticsGlitch.sink = sink);
      db.writeTxnSync(() => journal.captureSync(settings(1500)));
      final server = _ServerGlitch()..lose = 1;
      final outbox = LiveSyncOutboxGlitch(journal, server.call);
      await expectLater(outbox.push(), throwsA(isA<LiveSyncErrorGlitch>()));
      expect(await outbox.push(), isTrue);
      expect(server.bodies[1], server.bodies[0]);
      expect(rows('outbox').single.sealed, isTrue);
      expect(journal.getSync('remote', 'settings/glitch'), isNull);
      await drain(outbox);
      expect(server.batches.map((batch) => batch.length), [1000, 1000, 500]);
      expect({
        for (final batch in server.batches.skip(1))
          for (final change in batch) change['id'],
      }, hasLength(1500));
      expect(rows('conflict'), isEmpty);
      final remote = jsonDecode(
        journal.getSync('remote', 'settings/glitch')!.data,
      );
      expect(remote['fields'], hasLength(1500));
      expect(remote['revision'], '${server.revision}');
      expect(await outbox.push(), isFalse);
      expect(logs.join('\n'), contains('LiveSync push.failed '));
      expect(logs.join('\n'), contains('accepted=1000'));
      expect(logs.join('\n'), contains('accepted=500'));
      expect(logs.join('\n'), isNot(contains('extension_reading')));
      expect(logs.join('\n'), isNot(contains('rtl')));
      final requests = logs
          .where((line) => line.contains('LiveSync push.send '))
          .toList();
      final hash = RegExp(r'request_hash=\w+');
      expect(
        hash.firstMatch(requests[0])!.group(0),
        hash.firstMatch(requests[1])!.group(0),
      );
    },
  );

  test(
    'a saved oversize batch the server rejects is resent in parts',
    () async {
      db.writeTxnSync(() {
        journal.captureSync(settings(1200));
        final row = rows('outbox').single;
        final event = LiveSyncCodecGlitch(journal).prepare(row);
        row
          ..data = jsonEncode(event)
          ..sealed = true;
        journal.records.putSync(row);
        journal.records.putSync(
          journal.row('control', 'batch_v3', {
            'request': liveSyncBatchV3Glitch(
              journal,
              (event['mutations'] as List).cast<Map<String, dynamic>>(),
            ),
            'rows': [row.id],
          }),
        );
      });
      final server = _ServerGlitch(reject: (changes) => changes.length > 1000);
      final outbox = LiveSyncOutboxGlitch(journal, server.call);
      await drain(outbox);
      expect(
        jsonDecode(server.bodies.first)['groups'][0]['changes'].length,
        1200,
      );
      expect(server.batches.map((batch) => batch.length), [1000, 200]);
      expect(rows('conflict'), isEmpty);
      expect(
        jsonDecode(
          journal.getSync('remote', 'settings/glitch')!.data,
        )['fields'],
        hasLength(1200),
      );
    },
  );

  test(
    'a batch the server calls invalid parks only the row at fault',
    () async {
      db.writeTxnSync(() {
        for (var n = 1; n <= 5; n++) {
          db.mangas.liveGlitch.putSync(work(n));
        }
      });
      expect(rows('outbox'), hasLength(5));
      final server = _ServerGlitch(
        reject: (changes) =>
            changes.any((change) => change['entity']['url'] == '/work/3'),
      );
      final outbox = LiveSyncOutboxGlitch(journal, server.call);
      await drain(outbox);
      final parked = rows('conflict').single;
      expect(jsonDecode(parked.data)['reason'], 'invalid_batch');
      expect(jsonDecode(parked.data)['event']['after']['link'], '/work/3');
      expect(journal.getSync('control', 'batch_v3'), isNull);
      expect(server.states, hasLength(4));
      expect(rows('remote'), hasLength(4));
    },
  );

  test('two local chapters with one address never share a batch', () async {
    db.writeTxnSync(() {
      final manga = work(1);
      db.mangas.liveGlitch.putSync(manga);
      for (var n = 0; n < 2; n++) {
        db.chapters.liveGlitch.putSync(
          Chapter(
            mangaId: manga.id,
            name: 'chapter',
            url: '/chapter/1',
            isRead: true,
            lastPageRead: '3',
          ),
        );
      }
    });
    expect(rows('outbox'), hasLength(3));
    final server = _ServerGlitch();
    await drain(LiveSyncOutboxGlitch(journal, server.call));
    expect(server.batches, hasLength(2));
    expect(server.states, hasLength(2));
    expect(rows('conflict'), isEmpty);
  });
}
