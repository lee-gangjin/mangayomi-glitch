import 'dart:async';

import 'package:isar_community/isar.dart';
import 'package:mangayomi/eval/model/source_preference.dart';
import 'package:mangayomi/repositories/db.dart';
import 'package:mangayomi/glitch/repositories/source_preference_glitch.dart'; // GLITCH
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/repositories/db_write_queue.dart';
import 'package:mangayomi/utils/error_toast.dart';

class SourcePreferenceRepository {
  SourcePreference? findByKey(int? sourceId, String? key) {
    try {
      return isar.preferenceGlitch(sourceId, key); // GLITCH
    } catch (error, stackTrace) {
      recordError(
        error,
        stack: stackTrace,
        source: 'source_preference_repository',
      );
      return null;
    }
  }

  List<SourcePreference> getAll() {
    try {
      return isar.sourcePreferences.filter().idIsNotNull().findAllSync();
    } catch (error, stackTrace) {
      recordError(
        error,
        stack: stackTrace,
        source: 'source_preference_repository',
      );
      return [];
    }
  }

  List<SourcePreference> getAllForSource(int? sourceId) {
    if (sourceId == null) return [];
    try {
      return isar.sourcePreferences
          .filter()
          .sourceIdEqualTo(sourceId)
          .findAllSync();
    } catch (error, stackTrace) {
      recordError(
        error,
        stack: stackTrace,
        source: 'source_preference_repository',
      );
      return [];
    }
  }

  SourcePreferenceStringValue? findStringValueByKey(
    int? sourceId,
    String? key,
  ) {
    try {
      return isar.sourcePreferenceStringValues
          .filter()
          .sourceIdEqualTo(sourceId)
          .keyEqualTo(key)
          .findFirstSync();
    } catch (error, stackTrace) {
      recordError(
        error,
        stack: stackTrace,
        source: 'source_preference_repository',
      );
      return null;
    }
  }

  // Also updates the source's embedded preferenceList alongside the top-level SourcePreference row.
  Future<void> save(
    SourcePreference sourcePreference,
    Source source, {
    bool onlyIfAbsent = false, // GLITCH
  }) {
    final db = isar; // GLITCH
    final refreshed = takeRefreshedPreferencesGlitch(source); // GLITCH
    return dbWriteQueue.run(() => db.writeTxn(() async {
      final existing = await db.consolidatePreferenceGlitch(source.id, sourcePreference.key); // GLITCH
      if (onlyIfAbsent && existing != null) return; // GLITCH
      if (!await db.saveEmbeddedPreferenceGlitch(source, sourcePreference, refreshed)) return; // GLITCH
      await db.sourcePreferences.put(sourcePreference // GLITCH
        ..id = existing?.id ?? Isar.autoIncrement
        ..sourceId = source.id);
    }));
  }

  Future<void> saveStringValue(
    int sourceId,
    String key,
    String value,
    SourcePreferenceStringValue? existing,
  ) => dbWriteQueue.run(
    () => isar.writeTxn(() async {
      if (existing != null) {
        await isar.sourcePreferenceStringValues.put(existing..value = value);
      } else {
        await isar.sourcePreferenceStringValues.put(
          SourcePreferenceStringValue()
            ..key = key
            ..sourceId = sourceId
            ..value = value,
        );
      }
    }),
  );

  Future<T> transaction<T>(FutureOr<T> Function() body) =>
      dbWriteQueue.run(body);

  // Sync primitives below are for callers already inside a write transaction
  // opened by another repository's transaction()/writeTransaction() (e.g.
  // restoreRepository) — they don't queue on their own.
  void putAllSync(List<SourcePreference> preferences) =>
      isar.sourcePreferences.putAllSync(preferences);

  void clearSync() => isar.sourcePreferences.clearSync();
}

final sourcePreferenceRepository = SourcePreferenceRepository();
