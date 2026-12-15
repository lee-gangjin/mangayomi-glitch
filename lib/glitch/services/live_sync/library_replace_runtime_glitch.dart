part of 'runtime_glitch.dart';

extension LiveSyncLibraryReplacementGlitch on LiveSyncRuntimeGlitch {
  Map<String, dynamic>? get replacementFailure {
    final saved = journal?.getSync('control', 'library_replace_failure');
    return saved == null ? null : liveSyncMapGlitch(jsonDecode(saved.data));
  }

  Future<String> _replacementBackup(LiveSyncJournalGlitch j) async {
    final directory = Directory(
      '${(await getApplicationSupportDirectory()).path}/live_sync_backups',
    );
    await directory.create(recursive: true);
    final path = await _worker!.backup(directory.path);
    await dbWriteQueue.run(
      () => j.db.writeTxnSync(() {
        j.records.putSync(j.row('control', 'backup', path));
      }),
    );
    _status(backup: path);
    return path;
  }

  Future<void> _replaceServerLibrary() async {
    await _pumpIdle();
    // ignore: invalid_use_of_protected_member
    final session = ref.read(liveSyncAccountProviderGlitch).session;
    final refused = _initializing || _pumping
        ? 'sync_running'
        : readingSessionActiveGlitch
        ? 'reading_active'
        : session == null
        ? 'unauthorized'
        : null;
    if (refused != null || session == null) {
      _status(error: _adoptError = refused);
      return;
    }
    _initializing = true;
    _restorePaused = false;
    _stop(disposing: false);
    final j = LiveSyncJournalGlitch(app.isar, session.scope);
    _attach(j);
    final epoch = _epoch;
    final id = liveSyncIDGlitch();
    final staging = LiveSyncJournalGlitch(j.db, '${j.scope}/replace/$id');
    LiveSyncWorkerGlitch? uploadWorker;
    final watches = <StreamSubscription<void>>[];
    var changed = false;
    var begun = false;
    var committing = false;
    void failed(String code) {
      if (!committing) _adoptError = code;
      _status(busy: false, error: code);
    }

    _status(busy: true, phase: 'backup');
    try {
      await account.negotiate(refresh: true);
      if (!account.supportsLibraryReplace) {
        throw const LiveSyncErrorGlitch('incompatible_server');
      }
      await _settingsReady;
      if (_settingsFailed) {
        throw const LiveSyncErrorGlitch('settings_unavailable');
      }
      await account.selectLive(true);
      // ignore: invalid_use_of_protected_member
      if (!ref.read(liveSyncAccountProviderGlitch).liveSelected) {
        throw const LiveSyncErrorGlitch('sync_running');
      }
      await _replacementBackup(j);
      await dbWriteQueue.run(
        () => j.db.writeTxnSync(() {
          j.records.deleteByKeySync(
            j.recordKey('control', 'library_replace_failure'),
          );
        }),
      );
      for (final stream in [
        j.db.mangas.watchLazy(),
        j.db.chapters.watchLazy(),
        j.db.historys.watchLazy(),
        j.db.categorys.watchLazy(),
      ]) {
        watches.add(stream.listen((_) => changed = true));
      }
      await dbWriteQueue.run(
        () => j.db.writeTxnSync(() {
          staging.records
              .where()
              .filter()
              .scopeStartsWith('${j.scope}/replace/')
              .deleteAllSync();
          staging.records.putSync(
            staging.row('control', 'grouped_reader_settings', true),
          );
          staging.records.putSync(
            staging.row(
              'control',
              'lenient_identity',
              account.supportsLenientIdentity,
            ),
          );
        }),
      );
      uploadWorker = LiveSyncWorkerGlitch(staging);
      _status(phase: 'seed');
      await uploadWorker.seed(
        merge: true,
        settings: null,
        preferLocalSettings: false,
      );
      Future<Map<String, dynamic>> request(Map<String, dynamic> body) =>
          account.request(
            j.scope,
            'replace-library',
            protocol: account.syncProtocol,
            method: 'POST',
            body: {'id': id, ...body},
          );
      await request({'action': 'begin'});
      begun = true;
      var count = 0;
      while (await uploadWorker.push(account.syncProtocol, (batch) async {
        if (epoch != _epoch || changed) {
          throw const LiveSyncErrorGlitch('replacement_local_changed');
        }
        await request({'action': 'upload', 'part': count, 'batch': batch});
        count++;
        _status(phase: 'upload:$count');
        return {
          'id': batch['id'],
          'sequence': batch['sequence'],
          'states': [],
          'changes': [],
          'next_cursor': '',
          'has_more': false,
          'acks': [
            for (final group in batch['groups'] as List)
              for (final change in group['changes'] as List)
                {'id': change['id'], 'status': 'accepted', 'revision': '0'},
          ],
        };
      })) {}
      final rejected = staging.records
          .where()
          .filter()
          .scopeEqualTo(staging.scope)
          .group(
            (q) => q
                .kindEqualTo('parked')
                .or()
                .kindEqualTo('conflict')
                .or()
                .kindEqualTo('outbox'),
          );
      final failures = <LiveSyncRecordGlitch>[];
      final skipped = <LiveSyncRecordGlitch>[];
      for (final row in rejected.findAllSync()) {
        final data = liveSyncMapGlitch(jsonDecode(row.data));
        final missing = data['missing_local_key'];
        if (data['reason'] == 'missing_local_identity' &&
            missing is String &&
            ['source', 'work', 'chapter'].contains(missing.split('/').first)) {
          skipped.add(row);
          debugPrint(
            'Live Sync replacement $id: skipped ${data['local'] ?? row.entity}, missing $missing; original saved in backup',
          );
        } else {
          failures.add(row);
        }
      }
      final report = failures.isNotEmpty ? failures : skipped;
      if (report.isNotEmpty) {
        final items = <Map<String, dynamic>>[];
        for (final row in report.take(5000)) {
          final data = liveSyncMapGlitch(jsonDecode(row.data));
          final event = liveSyncMapGlitch(data['event'] ?? data);
          final after = liveSyncMapGlitch(event['after']);
          final local = data['local'] as String? ?? row.entity;
          final chapter = local.startsWith('history/')
              ? j.db.chapters.getSync(after['chapterId'] as int? ?? -1)
              : null;
          items.add({
            'name': after['name'] ?? chapter?.name ?? local,
            'local': local,
            'reason': data['reason'] ?? 'replacement_dependency_missing',
            if (data['missing_local_key'] != null)
              'missing_local_key': data['missing_local_key'],
          });
        }
        await dbWriteQueue.run(
          () => j.db.writeTxnSync(() {
            j.records.putSync(
              j.row('control', 'library_replace_failure', {
                'count': report.length,
                'items': items,
                'skipped': failures.isEmpty,
              }),
            );
          }),
        );
        if (failures.isNotEmpty) {
          throw const LiveSyncErrorGlitch('replacement_local_invalid');
        }
      }
      if (epoch != _epoch || changed) {
        throw const LiveSyncErrorGlitch('replacement_local_changed');
      }
      _status(phase: 'replace');
      await dbWriteQueue.run(
        () => j.db.writeTxnSync(() {
          j.records.putAllSync([
            j.row('control', 'library_replace_commit', {
              'id': id,
              'count': count,
              'protocol': account.syncProtocol,
            }),
            j.row('control', 'initialized', true),
            j.row('control', 'conflict_policy', 'server'),
          ]);
        }),
      );
      committing = true;
      await request({'action': 'commit', 'count': count});
      if (epoch != _epoch) return;
      await _receiveReplacement(j, epoch);
      _status(busy: false, synced: _now());
    } on LiveSyncErrorGlitch catch (error, st) {
      // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
      final detail = begun ? state.phase : 'before begin';
      recordError(
        error,
        stack: st,
        source: 'live_sync replace',
        detail: detail,
      );
      if (epoch == _epoch) failed(error.code);
    } catch (e, st) {
      recordError(e, stack: st, source: 'live_sync replace');
      if (epoch == _epoch) failed('sync_failed');
    } finally {
      for (final watch in watches) {
        await watch.cancel();
      }
      await uploadWorker?.close();
      await dbWriteQueue.run(
        () => j.db.writeTxnSync(() {
          staging.records
              .where()
              .filter()
              .scopeEqualTo(staging.scope)
              .deleteAllSync();
        }),
      );
      if (begun && !committing) {
        try {
          await account.request(
            j.scope,
            'replace-library',
            protocol: account.syncProtocol,
            method: 'POST',
            body: {'id': id, 'action': 'abort'},
          );
        } catch (_) {}
      }
      _initializing = false;
      if (epoch == _epoch) {
        // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
        _status(busy: false, phase: '', error: state.error);
        wake(immediate: true);
      }
    }
  }

  Future<void> _receiveReplacement(LiveSyncJournalGlitch j, int epoch) async {
    if (readingSessionActiveGlitch) {
      throw const LiveSyncErrorGlitch('library_replaced');
    }
    final pending = j.getSync('control', 'library_replacement_pending');
    final backup = pending == null
        ? await _replacementBackup(j)
        : jsonDecode(pending.data) as String;
    if (epoch != _epoch) return;
    final report = replacementFailure;
    _status(busy: true, phase: 'reset_library');
    j.applying = true;
    try {
      await dbWriteQueue.run(
        () => j.db.writeTxnSync(() {
          j.records.where().filter().scopeEqualTo(j.scope).deleteAllSync();
          j.records.putAllSync([
            if (report?['skipped'] == true)
              j.row('control', 'library_replace_failure', report!),
            j.row('control', 'library_replacement_pending', backup),
            j.row('control', 'backup', backup),
            j.row('control', 'initialized', true),
            j.row('control', 'conflict_policy', 'server'),
            j.row('control', 'grouped_reader_settings', true),
            j.row('control', 'twin_rule', 1),
            j.row(
              'control',
              'lenient_identity',
              account.supportsLenientIdentity,
            ),
          ]);
        }),
      );
      await _worker!.seed(
        merge: false,
        settings: null,
        preferLocalSettings: false,
      );
      await _snapshot(j, epoch, replacement: true);
      if (epoch != _epoch) return;
      await _worker!.replaceLocal();
      await _apply(j, epoch);
      if (epoch != _epoch) return;
      await dbWriteQueue.run(
        () => j.db.writeTxnSync(() {
          j.records.deleteByKeySync(
            j.recordKey('control', 'library_replacement_pending'),
          );
        }),
      );
      _status(busy: false, synced: _now());
    } finally {
      j.applying = false;
    }
  }
}
