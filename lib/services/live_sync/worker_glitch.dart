import 'dart:async';
import 'dart:isolate';

import 'package:flutter/services.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/repositories/db.dart' as app;
import 'package:mangayomi/eval/model/source_preference.dart';
import 'package:mangayomi/models/backup_password_fallback.dart';
import 'package:mangayomi/models/category.dart';
import 'package:mangayomi/models/changed.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/custom_button.dart';
import 'package:mangayomi/models/download.dart';
import 'package:mangayomi/models/history.dart';
import 'package:mangayomi/models/live_sync_record_glitch.dart';
import 'package:mangayomi/services/isar_size_glitch.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/models/sync_chapter_alias_glitch.dart';
import 'package:mangayomi/models/sync_preference.dart';
import 'package:mangayomi/models/track.dart';
import 'package:mangayomi/models/track_preference.dart';
import 'package:mangayomi/models/tracker_library_cache.dart';
import 'package:mangayomi/models/update.dart';
import 'package:mangayomi/services/live_sync/backup_glitch.dart';
import 'package:mangayomi/services/reader/reading_session_glitch.dart';
import 'package:mangayomi/repositories/db_write_queue.dart';
import 'package:mangayomi/services/live_sync/database_glitch.dart';
import 'package:mangayomi/repositories/live_sync_journal_glitch.dart';
import 'package:mangayomi/services/live_sync/outbox_glitch.dart';
import 'package:mangayomi/services/live_sync/diagnostics_glitch.dart';
import 'package:mangayomi/services/live_sync/account_glitch.dart';
import 'package:mangayomi/services/engine_workers_glitch.dart';

class LiveSyncWorkerGlitch {
  LiveSyncWorkerGlitch(LiveSyncJournalGlitch journal) {
    final db = journal.db;
    final schemas = [
      for (final schema in [
        MangaSchema,
        LiveSyncRecordGlitchSchema,
        ChangedPartSchema,
        ChapterSchema,
        SyncChapterAliasGlitchSchema,
        CategorySchema,
        CustomButtonSchema,
        UpdateSchema,
        HistorySchema,
        DownloadSchema,
        SourceSchema,
        SettingsSchema,
        TrackPreferenceSchema,
        TrackSchema,
        SyncPreferenceSchema,
        SourcePreferenceSchema,
        SourcePreferenceStringValueSchema,
        BackupPasswordFallbackSchema,
        TrackerLibraryCacheSchema,
      ])
        // ignore: invalid_use_of_protected_member
        if (db.getCollectionByNameInternal(schema.name) != null) schema,
    ];
    _events.listen(_receive);
    _ready = _spawn([
      _events.sendPort,
      db.directory!,
      db.name,
      schemas,
      journal.scope,
      RootIsolateToken.instance,
    ]);
    unawaited(_ready.then<void>((_) {}, onError: (Object _) {}));
  }

  final _events = ReceivePort();
  final _boot = Completer<SendPort>();
  final _pending = <int, Completer<dynamic>>{};
  final _requests =
      <int, Future<Map<String, dynamic>> Function(Map<String, dynamic>)>{};
  final _leases = <Completer<void>>{};
  late final Future<SendPort> _ready;
  int _nextId = 0;
  bool _closing = false;
  Object? _failure;
  Future<void>? _closed;
  bool get failed => _failure != null;

  Future<SendPort> _spawn(List<Object?> boot) async {
    try {
      engineWorkerGlitch(
        await Isolate.spawn(
          _entry,
          boot,
          debugName: 'glitch-live-sync',
          onError: _events.sendPort,
          onExit: _events.sendPort,
        ),
      );
      return await _boot.future;
    } catch (error) {
      _fail(error);
      _events.close();
      rethrow;
    }
  }

  void _fail(Object error) {
    _failure = error;
    if (!_boot.isCompleted) _boot.completeError(error);
    for (final pending in _pending.values) {
      pending.completeError(error);
    }
    _pending.clear();
    for (final lease in _leases) {
      if (!lease.isCompleted) lease.complete();
    }
  }

  void _receive(dynamic message) {
    if (message is SendPort) {
      _boot.complete(message);
      return;
    }
    if (message is! Map) {
      _fail(StateError('Live Sync worker stopped: $message'));
      _events.close();
      return;
    }
    if (message['type'] == 'diagnostic') {
      LiveSyncDiagnosticsGlitch.write(message['line'] as String);
      return;
    }
    if (message['type'] == 'write') {
      final reply = message['reply'] as SendPort;
      if (_closing) {
        reply.send(null);
        return;
      }
      final released = ReceivePort();
      LiveSyncDiagnosticsGlitch.event('write.wait', repeated: true);
      final done = Completer<void>();
      _leases.add(done);
      released.listen((_) {
        if (!done.isCompleted) done.complete();
      });
      unawaited(
        dbWriteQueue
            .run(() async {
              if (done.isCompleted) return;
              if (_closing) {
                reply.send(null);
                done.complete();
                return;
              }
              reply.send([released.sendPort, readingSessionActiveGlitch]);
              LiveSyncDiagnosticsGlitch.event('write.acquired', repeated: true);
              await done.future;
            })
            .whenComplete(() {
              released.close();
              _leases.remove(done);
            }),
      );
      return;
    }
    final id = message['id'] as int;
    if (message['type'] == 'request') {
      final reply = message['reply'] as SendPort;
      final request = _requests[id];
      unawaited(() async {
        try {
          if (request == null || _closing) {
            throw StateError('Live Sync request cancelled');
          }
          reply.send({
            'result': await request(message['body'] as Map<String, dynamic>),
          });
        } catch (error, stack) {
          reply.send({'error': error, 'stack': stack});
        }
      }());
      return;
    }
    final pending = _pending.remove(id);
    _requests.remove(id);
    if (pending == null) return;
    if (message.containsKey('error')) {
      pending.completeError(
        message['error'] as Object,
        message['stack'] as StackTrace,
      );
    } else {
      pending.complete(message['result']);
    }
  }

  Future<T> _call<T>(
    String command,
    Map<String, dynamic> args, {
    Future<Map<String, dynamic>> Function(Map<String, dynamic>)? request,
  }) async {
    if (_failure != null) throw _failure!;
    if (_closing && command != 'close') {
      throw StateError('Live Sync worker closing');
    }
    final port = await _ready;
    if (_failure != null) throw _failure!;
    if (_closing && command != 'close') {
      throw StateError('Live Sync worker closing');
    }
    final id = _nextId++;
    final result = Completer<T>();
    _pending[id] = result;
    if (request != null) _requests[id] = request;
    LiveSyncDiagnosticsGlitch.event(
      'worker.$command.queued',
      counts: {'command': id},
    );
    port.send({
      'id': id,
      'operation': LiveSyncDiagnosticsGlitch.operation,
      'command': command,
      ...args,
    });
    return result.future;
  }

  Future<bool> push(
    int protocol,
    Future<Map<String, dynamic>> Function(Map<String, dynamic>) request,
  ) => _call('push', {'protocol': protocol}, request: request);

  Future<String> backup(
    String directory, {
    Map<String, String> glitchSettings = const {},
  }) => _call('backup', {
    'directory': directory,
    'glitchSettings': glitchSettings,
  });

  Future<void> seed({
    required bool merge,
    required LiveSyncSettingsGlitch? settings,
    required bool preferLocalSettings,
  }) => _call('seed', {
    'merge': merge,
    'settings': settings,
    'preferLocalSettings': preferLocalSettings,
  });
  Future<void> apply() => _call('apply', {});
  Future<void> replaceLocal() => _call('replace', {});
  Future<void> repairCatalog(String backupPath) =>
      _call('repair', {'path': backupPath});
  Future<void> repairGhostChapters() => _call('repair_ghosts', {});
  Future<bool> stageChanges(
    Map<String, dynamic> response, {
    bool allowDelta = false,
    bool allowFields = false,
    bool socket = false,
  }) => _call('changes', {
    'response': response,
    'allowDelta': allowDelta,
    'allowFields': allowFields,
    'socket': socket,
  });
  Future<void> stageSnapshot(
    Map<String, dynamic> response,
    Map<String, dynamic> progress,
  ) => _call('snapshot', {'response': response, 'progress': progress});
  Future<void> promoteSnapshot(Map<String, dynamic> progress) =>
      _call('promote', {'progress': progress});

  Future<void> close() => _closed ??= () async {
    _closing = true;
    try {
      await _call<void>('close', {});
    } finally {
      _events.close();
    }
  }();

  static Future<void> _entry(List<Object?> boot) async {
    final parent = boot[0] as SendPort;
    try {
      final token = boot[5] as RootIsolateToken?;
      if (token != null) {
        BackgroundIsolateBinaryMessenger.ensureInitialized(token);
      }
      final db = await Isar.open(
        (boot[3] as List).cast<CollectionSchema<dynamic>>(),
        directory: boot[1] as String,
        name: boot[2] as String,
        maxSizeMiB: isarMaxSizeMiBGlitch(
          boot[1] as String,
          name: boot[2] as String,
        ),
        compactOnLaunch: isarCompactConditionGlitch,
        inspector: false,
      );
      app.isar = db;
      final journal = LiveSyncJournalGlitch(db, boot[4] as String);
      LiveSyncDiagnosticsGlitch.scope = journal.scope;
      LiveSyncDiagnosticsGlitch.sink = (line) =>
          parent.send({'type': 'diagnostic', 'line': line});
      final commands = ReceivePort();
      parent.send(commands.sendPort);
      LiveSyncOutboxGlitch? sender;
      var activeId = 0;
      Future<Map<String, dynamic>> request(Map<String, dynamic> body) async {
        final reply = ReceivePort();
        try {
          parent.send({
            'type': 'request',
            'id': activeId,
            'body': body,
            'reply': reply.sendPort,
          });
          final response = await reply.first as Map;
          if (response.containsKey('error')) {
            Error.throwWithStackTrace(
              response['error'] as Object,
              response['stack'] as StackTrace,
            );
          }
          return response['result'] as Map<String, dynamic>;
        } finally {
          reply.close();
        }
      }

      Future<T> write<T>(FutureOr<T> Function() action) async {
        final reply = ReceivePort();
        parent.send({'type': 'write', 'reply': reply.sendPort});
        final lease = await reply.first as List?;
        reply.close();
        if (lease == null) throw StateError('Live Sync worker closing');
        final release = lease[0] as SendPort;
        readingSessionActiveGlitch = lease[1] as bool;
        try {
          return await action();
        } finally {
          release.send(null);
        }
      }

      final database = LiveSyncDatabaseGlitch(journal, write);
      await for (final raw in commands) {
        final command = raw as Map;
        activeId = command['id'] as int;
        LiveSyncDiagnosticsGlitch.operation = command['operation'] as int;
        final elapsed = Stopwatch()..start();
        LiveSyncDiagnosticsGlitch.event(
          'worker.${command['command']}.start',
          counts: {'command': activeId},
        );
        try {
          Object? result;
          switch (command['command']) {
            case 'push':
              final protocol = command['protocol'] as int;
              if (sender?.protocol != protocol) {
                sender = LiveSyncOutboxGlitch(
                  journal,
                  request,
                  protocol: protocol,
                  write: write,
                );
              }
              result = await sender!.push();
            case 'backup':
              result = await write(
                () => writeLiveSyncBackupGlitch(
                  journal.db,
                  command['directory'] as String,
                  glitchSettings:
                      command['glitchSettings'] as Map<String, String>,
                ),
              );
            case 'seed':
              await database.seed(
                merge: command['merge'] as bool,
                settings: command['settings'] as LiveSyncSettingsGlitch?,
                preferLocalSettings: command['preferLocalSettings'] as bool,
              );
            case 'apply':
              await database.apply();
            case 'replace':
              await database.replaceLocal();
            case 'repair':
              await database.repairCatalog(command['path'] as String);
            case 'repair_ghosts':
              await database.repairGhostChapters();
            case 'changes':
              result = await database.stageChanges(
                command['response'] as Map<String, dynamic>,
                allowDelta: command['allowDelta'] == true,
                allowFields: command['allowFields'] == true,
                socket: command['socket'] == true,
              );
            case 'snapshot':
              await database.stageSnapshot(
                command['response'] as Map<String, dynamic>,
                command['progress'] as Map<String, dynamic>,
              );
            case 'promote':
              await database.promoteSnapshot(
                command['progress'] as Map<String, dynamic>,
              );
            case 'close':
              settingsRepository.forget();
              await db.close();
              commands.close();
          }
          LiveSyncDiagnosticsGlitch.event(
            'worker.${command['command']}.complete',
            counts: {'ms': elapsed.elapsedMilliseconds},
          );
          parent.send({'id': activeId, 'result': result});
        } catch (error, stack) {
          LiveSyncDiagnosticsGlitch.event(
            'worker.${command['command']}.failed',
            reason: error is LiveSyncErrorGlitch ? error.code : 'sync_failed',
            error: error,
            counts: {'ms': elapsed.elapsedMilliseconds},
            repeated: true,
          );
          parent.send({'id': activeId, 'error': error, 'stack': stack});
        }
        if (command['command'] == 'close') break;
      }
    } catch (error, stack) {
      Error.throwWithStackTrace(error, stack);
    }
  }
}
