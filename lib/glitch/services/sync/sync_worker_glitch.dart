import 'dart:async';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:mangayomi/repositories/db.dart';
import 'package:mangayomi/models/sync_preference.dart';
import 'package:mangayomi/providers/sync_providers.dart';
import 'package:mangayomi/providers/storage_provider.dart';
import 'package:mangayomi/services/sync/sync_change_collector.dart';
import 'package:mangayomi/glitch/services/sync/sync_entity_applier_glitch.dart';
import 'package:mangayomi/glitch/services/sync/sync_chapters_glitch.dart';
import 'package:mangayomi/utils/log/logger.dart';
import 'package:mangayomi/glitch/services/engine_workers_glitch.dart';

class _Boot {
  final SendPort sendPort;
  final RootIsolateToken? rootToken;
  final String? dbPath;
  final bool initCore;
  const _Boot({
    required this.sendPort,
    required this.rootToken,
    required this.dbPath,
    required this.initCore,
  });
}

class GlitchSyncWorker {
  GlitchSyncWorker._();

  Isolate? _isolate;
  SendPort? _commands;
  ReceivePort? _events;
  final Map<int, Completer<dynamic>> _pending = {};
  var _nextId = 0;

  static GlitchSyncWorker? active;

  static Future<GlitchSyncWorker?> start({
    String? dbPath,
    bool initCore = false,
    bool allowWithoutRootToken = false,
  }) async {
    final token = RootIsolateToken.instance;
    if (token == null && !allowWithoutRootToken) return null;
    final worker = GlitchSyncWorker._();
    try {
      await worker._spawn(
        _Boot(
          sendPort: (worker._events = ReceivePort()).sendPort,
          rootToken: token,
          dbPath: dbPath,
          initCore: initCore,
        ),
      );
      return worker;
    } catch (e) {
      AppLogger.log(
        'Sync worker: could not start, running in-process: $e',
        logLevel: LogLevel.warning,
      );
      await worker.stop();
      return null;
    }
  }

  Future<void> _spawn(_Boot boot) async {
    final ready = Completer<SendPort>();
    _events!.listen((message) {
      if (message is SendPort) {
        if (!ready.isCompleted) ready.complete(message);
        return;
      }
      if (message is Map) {
        final id = message['id'] as int;
        final completer = _pending.remove(id);
        if (completer == null) return;
        if (message['ok'] == true) {
          completer.complete(message['data']);
        } else {
          completer.completeError(StateError(message['error'].toString()));
        }
      }
    });
    _isolate = engineWorkerGlitch(
      await Isolate.spawn(_entry, boot, debugName: 'glitch-sync-worker'),
    );
    _commands = await ready.future.timeout(const Duration(seconds: 30));
  }

  Future<T> _call<T>(Map<String, dynamic> command) {
    final id = _nextId++;
    final completer = Completer<T>();
    _pending[id] = completer;
    _commands!.send({...command, 'id': id});
    return completer.future;
  }

  Future<Map<String, dynamic>> collectWire({
    required int since,
    int? forcedUpdatedAt,
  }) async {
    final result = await _call<dynamic>({
      'cmd': 'collect',
      'since': since,
      'forcedUpdatedAt': forcedUpdatedAt,
    });
    return Map<String, dynamic>.from(result as Map);
  }

  Future<bool> apply(Map<String, dynamic> response) async =>
      await _call<dynamic>({'cmd': 'apply', 'response': response}) == true;

  Future<void> stop() async {
    try {
      if (_commands != null) {
        await _call<dynamic>({'cmd': 'stop'})
            .timeout(const Duration(seconds: 10), onTimeout: () => null);
      }
    } catch (_) {}
    _isolate?.kill(priority: Isolate.immediate);
    _isolate = null;
    _events?.close();
    _events = null;
    _commands = null;
    for (final c in _pending.values) {
      if (!c.isCompleted) c.completeError(StateError('sync worker stopped'));
    }
    _pending.clear();
  }

  static Future<void> stopActive() async {
    final w = active;
    active = null;
    await w?.stop();
  }

  static Future<bool> applyPage(Map<String, dynamic> response) {
    final w = active;
    if (w != null) return w.apply(response);
    return const SyncEntityApplierGlitch().apply(response);
  }

  static Future<void> _entry(_Boot boot) async {
    final port = ReceivePort();
    try {
      if (boot.rootToken != null) {
        BackgroundIsolateBinaryMessenger.ensureInitialized(boot.rootToken!);
      }
      if (boot.initCore) await Isar.initializeIsarCore(download: true);
      isar = await StorageProvider().initDB(boot.dbPath, inspector: kDebugMode);
    } catch (e) {
      boot.sendPort.send({'id': -1, 'ok': false, 'error': 'boot: $e'});
      port.close();
      return;
    }
    boot.sendPort.send(port.sendPort);
    var repaired = false;
    await for (final message in port) {
      if (message is! Map) continue;
      final id = message['id'] as int;
      try {
        switch (message['cmd']) {
          case 'collect':
            if (!repaired) {
              await repairSyncChaptersGlitch();
              repaired = true;
            }
            final wire = glitchCollectWire(
              since: message['since'] as int,
              forcedUpdatedAt: message['forcedUpdatedAt'] as int?,
            );
            boot.sendPort.send({'id': id, 'ok': true, 'data': wire});
          case 'apply':
            final changed = await const SyncEntityApplierGlitch().apply(
              Map<String, dynamic>.from(message['response'] as Map),
            );
            boot.sendPort.send({'id': id, 'ok': true, 'data': changed});
          case 'stop':
            settingsRepository.forget();
            await isar.close();
            boot.sendPort.send({'id': id, 'ok': true, 'data': null});
            port.close();
            return;
          default:
            throw StateError('unknown command ${message['cmd']}');
        }
      } catch (e, st) {
        boot.sendPort.send({'id': id, 'ok': false, 'error': '$e\n$st'});
      }
    }
  }
}

Future<ChangedRows> glitchCollectChangedRows(
  SyncPreference prefs,
  Synching notifier,
) async {
  final since = prefs.since ?? 0;
  final deletions = glitchCollectDeletions(notifier);
  final wire = await _collectWire(since: since);
  return glitchChangedRowsFromWire(
    wire,
    deleted: deletions.deleted,
    deletionActionsToClear: deletions.actions,
  );
}

Future<ChangedRows> glitchCollectAllRows({required int forcedUpdatedAt}) async {
  final wire = await _collectWire(since: 0, forcedUpdatedAt: forcedUpdatedAt);
  return glitchChangedRowsFromWire(wire);
}

Future<Map<String, dynamic>> _collectWire({
  required int since,
  int? forcedUpdatedAt,
}) async {
  GlitchSyncWorker.active ??= await GlitchSyncWorker.start();
  final worker = GlitchSyncWorker.active;
  if (worker != null) {
    try {
      return await worker.collectWire(
        since: since,
        forcedUpdatedAt: forcedUpdatedAt,
      );
    } catch (e) {
      AppLogger.log(
        'Sync worker: collect failed, running in-process: $e',
        logLevel: LogLevel.warning,
      );
      await GlitchSyncWorker.stopActive();
    }
  }
  await repairSyncChaptersGlitch();
  return glitchCollectWire(since: since, forcedUpdatedAt: forcedUpdatedAt);
}
