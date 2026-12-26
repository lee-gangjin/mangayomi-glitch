import 'package:mangayomi/glitch/repositories/live_sync_journal_glitch.dart'; // GLITCH

import 'dart:async';

import 'package:isar_community/isar.dart';
import 'package:mangayomi/repositories/db.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/repositories/db_write_queue.dart';
import 'package:mangayomi/utils/error_toast.dart';

class SettingsRepository {
  Settings? _cached;
  Isar? _cachedFor;
  StreamSubscription<void>? _changes;

  Settings? _read() {
    if (!identical(_cachedFor, isar)) {
      forget();
      _cachedFor = isar;
      _changes = isar.settings
          .watchObjectLazy(227)
          .listen((_) => _cached = null);
    }
    return _cached ??= isar.settings.getSync(227);
  }

  void invalidate() => _cached = null;

  void forget() {
    _changes?.cancel();
    _changes = null;
    _cachedFor = null;
    _cached = null;
  }

  Settings get current => _read()!;

  Settings? get currentOrNull {
    try {
      return _read();
    } catch (error, stackTrace) {
      recordError(error, stack: stackTrace, source: 'settings_repository');
      return null;
    }
  }

  Settings? _fresh() {
    try {
      return isar.settings.getSync(227);
    } catch (error, stackTrace) {
      recordError(error, stack: stackTrace, source: 'settings_repository');
      return null;
    }
  }

  Future<Settings?> get currentAsync => isar.settings.get(227);

  List<Settings> getAll() => isar.settings.filter().idIsNotNull().findAllSync();

  Stream<Settings> watch() => isar.settings
      .where()
      .idEqualTo(227)
      .watch(fireImmediately: true)
      .map((l) {
        _cached = null;
        return l.firstOrNull ?? Settings();
      });

  Stream<void> watchLazy([Isar? db]) =>
      (db ?? isar).settings.watchObjectLazy(227).map((_) {
        _cached = null;
      });

  Future<void> update(void Function(Settings s) mutate) => dbWriteQueue.run(() {
    isar.writeTxnSync(() {
      // A damaged/partially-created database must not turn every settings
      // control into a null-check crash. Recreate the singleton row with its
      // model defaults and apply the requested change in the same transaction.
      final s = _fresh() ?? Settings();
      mutate(s);
      s.updatedAt = DateTime.now().millisecondsSinceEpoch;
      putSync(s);
    });
  });

  // Like update(), but leaves updatedAt alone: for app state this device keeps
  // (when Updates was last seen), which is not a settings change and must not
  // make this device's settings win the next sync.
  Future<void> updateLocalState(void Function(Settings s) mutate) =>
      dbWriteQueue.run(() {
        isar.writeTxnSync(() {
          final s = _fresh() ?? Settings();
          mutate(s);
          putSync(s);
        });
      });

  // For callers that already hold the Settings instance to mutate (e.g. a family
  // provider's cached param) rather than wanting a freshly-fetched one.
  Future<void> save(Settings s) => dbWriteQueue.run(() {
    isar.writeTxnSync(() {
      s.updatedAt = DateTime.now().millisecondsSinceEpoch;
      putSync(s);
    });
  });

  // Sync primitive below is for callers already inside a write transaction
  // opened by transaction()/writeTransaction() — it doesn't queue on its own.
  void putSync(Settings s) {
    isar.settings.liveGlitch.putSync(s);
    _cached = null;
  }

  void putSyncIn(Isar db, Settings s) {
    db.settings.putSync(s);
    _cached = null;
  }

  Future<int> putAsync(Settings s, [Isar? db]) =>
      (db ?? isar).settings.liveGlitch.put(s).whenComplete(invalidate);

  void putAllSync(List<Settings> settingsList) {
    isar.settings.liveGlitch.putAllSync(settingsList);
    _cached = null;
  }

  void clearSync() {
    isar.settings.liveGlitch.clearSync();
    _cached = null;
  }

  // Escape hatch for Settings-rooted transactions too specific to name
  // (e.g. first-run seeding).
  Future<T> transaction<T>(FutureOr<T> Function() body) =>
      dbWriteQueue.run(body).whenComplete(invalidate);

  // Same, but opens the write transaction too, so callers never touch isar.
  Future<T> writeTransaction<T>(T Function() body) =>
      dbWriteQueue.run(() => isar.writeTxnSync(body)).whenComplete(invalidate);

  Future<T> writeTransactionAsync<T>(Future<T> Function() body) =>
      dbWriteQueue.run(() => isar.writeTxn(body)).whenComplete(invalidate);
}

final settingsRepository = SettingsRepository();
