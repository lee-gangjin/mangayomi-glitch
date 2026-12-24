import 'package:isar_community/isar.dart';
import 'package:mangayomi/models/download.dart';
import 'package:mangayomi/repositories/db.dart';
import 'package:mangayomi/repositories/db_write_queue.dart';
import 'package:mangayomi/repositories/download_repository.dart';

import 'package:mangayomi/glitch/models/download_job_glitch.dart';

class DownloadStoreGlitch {
  const DownloadStoreGlitch();

  Future<List<Download>> pending() async {
    final rows = await downloadRepository.getPendingStarted();
    for (final row in rows) {
      if (!row.chapter.isLoaded) row.chapter.loadSync();
      final chapter = row.chapter.value;
      if (chapter != null && !chapter.manga.isLoaded) chapter.manga.loadSync();
    }
    return rows;
  }

  Download? row(int id) => isar.downloads.getSync(id);

  Download? currentRow(int id, int generation) {
    final entry = row(id);
    if (entry == null ||
        entry.generation != generation ||
        entry.isStartDownload != true ||
        entry.isDownload == true) {
      return null;
    }
    return entry;
  }

  Future<bool> _update(
    int id,
    int generation,
    void Function(Download) change,
  ) => dbWriteQueue.run(
    () => isar.writeTxnSync(() {
      final entry = currentRow(id, generation);
      if (entry == null) return false;
      change(entry);
      isar.downloads.putSync(entry);
      return true;
    }),
  );

  Future<bool> stage(int id, int generation, DownloadStageGlitch stage) =>
      _update(id, generation, (entry) {
        entry
          ..phase = stage.name
          ..detail = null
          ..retryAt = 0
          ..failed = 0;
      });

  Future<bool> progress(int id, int generation, int percent) =>
      _update(id, generation, (entry) {
        entry
          ..succeeded = percent.clamp(0, 100)
          ..total = 100;
      });

  Future<bool> plan(int id, int generation, String? plan) =>
      _update(id, generation, (entry) => entry.transferPlan = plan);

  Future<bool> wait(
    int id,
    int generation,
    DownloadWaitGlitch wait, {
    int retryAt = 0,
    int? attempts,
    bool refresh = false,
    String? message,
  }) => _update(id, generation, (entry) {
    entry
      ..phase = DownloadStageGlitch.waiting.name
      ..detail = message == null ? wait.name : '${wait.name}|$message'
      ..retryAt = retryAt
      ..attempts = attempts ?? entry.attempts
      ..transferPlan = refresh ? null : entry.transferPlan;
  });

  Future<bool> fail(int id, int generation, String detail) =>
      _update(id, generation, (entry) {
        entry
          ..phase = DownloadStageGlitch.failed.name
          ..detail = detail
          ..retryAt = 0
          ..transferPlan = null
          ..isStartDownload = false
          ..succeeded = 0
          ..failed = 1;
      });

  Future<bool> complete(int id, int generation) =>
      _update(id, generation, (entry) {
        entry
          ..phase = DownloadStageGlitch.complete.name
          ..detail = null
          ..retryAt = 0
          ..attempts = 0
          ..transferPlan = null
          ..succeeded = 100
          ..total = 100
          ..failed = 0
          ..isDownload = true
          ..isStartDownload = false;
      });

  Future<bool> returned(int id, int generation) => dbWriteQueue.run(
    () => isar.writeTxnSync(() {
      final entry = currentRow(id, generation);
      if (entry == null ||
          DownloadStageGlitch.of(entry) != DownloadStageGlitch.handed) {
        return false;
      }
      entry.phase = DownloadStageGlitch.queued.name;
      isar.downloads.putSync(entry);
      return true;
    }),
  );

  Future<void> pause(List<int> ids) => dbWriteQueue.run(
    () => isar.writeTxnSync(() {
      for (final id in ids) {
        final entry = isar.downloads.getSync(id);
        if (entry == null ||
            entry.isDownload == true ||
            entry.isStartDownload != true) {
          continue;
        }
        entry
          ..phase = DownloadStageGlitch.paused.name
          ..detail = null
          ..retryAt = 0
          ..isStartDownload = false;
        isar.downloads.putSync(entry);
      }
    }),
  );

  Future<int> recover() => dbWriteQueue.run(
    () => isar.writeTxnSync(() {
      final rows = isar.downloads
          .filter()
          .idIsNotNull()
          .isDownloadEqualTo(false)
          .isStartDownloadEqualTo(true)
          .findAllSync();
      var changed = 0;
      for (final entry in rows) {
        final stage = DownloadStageGlitch.of(entry);
        if (stage == DownloadStageGlitch.waiting && entry.detail == 'app') {
          entry.detail = null;
          entry.retryAt = 0;
        } else if (!stage.running && stage != DownloadStageGlitch.handed) {
          continue;
        }
        entry.phase = DownloadStageGlitch.queued.name;
        isar.downloads.putSync(entry);
        changed++;
      }
      return changed;
    }),
  );
}
