import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/glitch/models/live_sync_record_glitch.dart';
import 'package:mangayomi/glitch/repositories/live_sync_journal_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/protocol_v3_glitch.dart';

void main() {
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
