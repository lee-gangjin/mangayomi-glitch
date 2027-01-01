import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/services/live_sync/database_glitch.dart';
import 'package:mangayomi/repositories/db_write_queue.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/models/live_sync_record_glitch.dart';
import 'package:mangayomi/repositories/live_sync_journal_glitch.dart';
import 'package:mangayomi/services/live_sync/protocol_v3_glitch.dart';

void main() {
  test('field deltas retain omitted fields and require the cursor and lifecycle base', () async {
    await Isar.initializeIsarCore(download: true);
    final dir = Directory.systemTemp.createTempSync('field_delta');
    final db = await Isar.open([
      LiveSyncRecordGlitchSchema,
    ], directory: dir.path);
    addTearDown(() async {
      await db.close(deleteFromDisk: true);
      dir.deleteSync(recursive: true);
    });
    final journal = LiveSyncJournalGlitch(db, 'test');
    for (final kind in ['settings', 'category', 'work', 'chapter']) {
      final base = <String, dynamic>{
        'id': kind,
        'entity': {
          'kind': kind,
          'url': kind == 'settings' ? 'glitch' : '/test',
        },
        'generation': '1',
        'read_generation': '1',
        'lifecycle_revision': '1',
        if (kind == 'chapter') 'work_generation': '1',
        'revision': '2',
        'deleted': false,
        'fields': {
          'unchanged': {'revision': '1', 'value': 'kept'},
          'changed': {'revision': '2', 'value': false},
        },
      };
      final delta = <String, dynamic>{
        ...base,
        'delta': true,
        'revision': '4',
        'read_generation': '2',
        'aliases': ['current'],
        'fields': {
          'changed': {'revision': '4', 'value': true},
        },
      };
      db.writeTxnSync(
        () => journal.records.putAllSync([
          journal.row('server', 'unmapped/$kind', base),
          journal.row('control', 'cursor', 'known'),
        ]),
      );
      Map<String, dynamic>? expand(
        Map<String, dynamic> wire, {
        String cursor = 'known',
        bool fields = true,
      }) => liveSyncExpandProgressGlitch(
        journal,
        {
          'changes': [wire],
        },
        'changes',
        allowDelta: true,
        allowFields: fields,
        expectedCursor: cursor,
      );
      final actual = (expand(delta)!['changes'] as List).single as Map;
      expect(actual['fields'], {
        ...base['fields'] as Map,
        ...delta['fields'] as Map,
      });
      expect(actual['read_generation'], '2');
      expect(actual['aliases'], ['current']);
      final database = LiveSyncDatabaseGlitch(journal, dbWriteQueue.run);
      final unrelated = {
        ...base,
        'id': 'unrelated-$kind',
        'entity': {'kind': 'category', 'url': 'unrelated-$kind'},
      };
      expect(
        await database.stageChanges(
          {
            'from_cursor': 'known',
            'next_cursor': 'must-not-advance',
            '_field_delta_ready': true,
            'changes': [
              unrelated,
              {...delta, 'generation': 'wrong'},
            ],
          },
          allowDelta: true,
          allowFields: true,
        ),
        false,
      );
      expect(journal.getSync('server', 'unmapped/unrelated-$kind'), isNull);
      expect(journal.getSync('control', 'cursor')!.data, jsonEncode('known'));
      expect(journal.getSync('control', 'field_delta_ready'), isNull);
      expect(actual.containsKey('delta'), false);
      expect(expand(delta, cursor: 'stale'), isNull);
      expect(expand(delta, fields: false), isNull);
      for (final key in [
        'id',
        'generation',
        'lifecycle_revision',
        'work_generation',
      ]) {
        expect(
          expand({...delta, key: 'different'}),
          isNull,
          reason: '$kind $key',
        );
      }
      expect(expand({...delta, 'deleted': true}), isNull);
      expect(
        expand({
          ...delta,
          'fields': {
            'changed': {'revision': '5', 'value': true},
          },
        }),
        isNull,
      );
      expect(journal.getSync('control', 'cursor')!.data, '"known"');
    }
  });
  test('server progress vectors reconstruct only on a matching base', () async {
    await Isar.initializeIsarCore(download: true);
    final directory = Directory.systemTemp.createTempSync('delta_v3');
    final db = await Isar.open([
      LiveSyncRecordGlitchSchema,
    ], directory: directory.path);
    addTearDown(() async {
      await db.close(deleteFromDisk: true);
      directory.deleteSync(recursive: true);
    });
    final journal = LiveSyncJournalGlitch(db, 'test');
    final vectors = jsonDecode(
      File('test/glitch/services/live_sync/performance_vectors_glitch.json')
          .readAsStringSync(),
    ) as List;
    for (final vector in vectors) {
      final wire = vector['wire'];
      final key = 'unmapped/${wire['id']}';
      void save(Object base) => db.writeTxnSync(() {
        journal.records.putSync(journal.row('server', key, base));
      });
      Map<String, dynamic>? expand({bool socket = false, bool allow = true}) =>
          liveSyncExpandProgressGlitch(
            journal,
            {
              'changes': [wire],
            },
            'changes',
            allowDelta: allow,
            socket: socket,
          );
      if (wire['delta'] == true) {
        expect(expand(allow: false), isNull);
        for (final field in ['id', 'generation', 'work_generation']) {
          save({...vector['base'] as Map, field: 'other'});
          expect(expand(), isNull);
        }
        save(vector['base']);
        if (wire['fields']['progress']['revision'] != wire['revision']) {
          expect(expand(socket: true), isNull);
        }
      }
      expect(expand()?['changes'], [vector['state']], reason: vector['name']);
    }
  });

  test(
    'only adjacent equal identities share a group and sequence advances',
    () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      await Isar.initializeIsarCore(download: true);
      final directory = Directory.systemTemp.createTempSync('protocol_v3');
      final db = await Isar.open([
        LiveSyncRecordGlitchSchema,
      ], directory: directory.path);
      addTearDown(() async {
        await db.close(deleteFromDisk: true);
        directory.deleteSync(recursive: true);
      });
      final journal = LiveSyncJournalGlitch(db, 'test');
      Map<String, dynamic> mutation(
        String url,
        String generation, {
        String? parent,
      }) => {
        'entity': {'kind': 'chapter', 'url': url},
        'generation': generation,
        'work_generation': ?parent,
        'field': 'progress',
        'value': 7,
        'device_seq': '9',
      };
      late Map<String, dynamic> batch;
      db.writeTxnSync(() {
        batch = liveSyncBatchV3Glitch(journal, [
          for (var i = 0; i < 1000; i++) mutation('/a', '1'),
          mutation('/a', '2'),
          mutation('/a', '2', parent: '3'),
          mutation('/b', '2', parent: '3'),
          mutation('/a', '1'),
        ]);
      });
      final groups = batch['groups'] as List;
      expect(groups.map((g) => (g['changes'] as List).length), [
        1000,
        1,
        1,
        1,
        1,
      ]);
      expect(groups.first['changes'].first, {'field': 'progress', 'value': 7});
      expect(batch['sequence'], '1');
      db.writeTxnSync(() => batch = liveSyncBatchV3Glitch(journal, []));
      expect(batch['groups'], isEmpty);
      expect(batch['sequence'], '2');
    },
  );
}
