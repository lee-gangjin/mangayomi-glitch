part of 'runtime_glitch.dart';

extension LiveSyncV3RuntimeGlitch on LiveSyncRuntimeGlitch {
  Future<void> _prepareV3(LiveSyncJournalGlitch j, int epoch) async {
    if (j.getSync('control', 'sync_protocol')?.data == '3') return;
    if (readingSessionActiveGlitch) {
      throw const LiveSyncErrorGlitch('reading_active');
    }
    if (j.getSync('control', 'v3_migration_backup') == null) {
      final backup = await _replacementBackup(j);
      await dbWriteQueue.run(
        () => j.db.writeTxnSync(() {
          j.records.putSync(j.row('control', 'v3_migration_backup', backup));
        }),
      );
    }
    if (epoch != _epoch) return;
    await dbWriteQueue.run(
      () => j.db.writeTxnSync(() {
        for (final row
            in j.records
                .where()
                .scopeKindEqualTo(j.scope, 'outbox')
                .filter()
                .sealedEqualTo(true)
                .findAllSync()) {
          j.records.putSync(
            j.row('conflict', row.key, {
              'local': row.entity,
              'event': jsonDecode(row.data),
              'reason': 'protocol_migration_review',
            })..entity = row.entity,
          );
          j.records.deleteSync(row.id);
        }
        j.records.deleteByKeySync(j.recordKey('control', 'batch_v2'));
      }),
    );
    await _snapshot(j, epoch);
    if (epoch == _epoch) await _pull(j, epoch);
  }
}
