import 'package:mangayomi/glitch/services/live_sync/runtime_glitch.dart'; // GLITCH
import 'package:mangayomi/glitch/modules/more/data_and_storage/providers/glitch_settings_restore_glitch.dart'; // GLITCH
import 'dart:async';

import 'package:archive/archive_io.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mangayomi/services/background_work/background_work.dart';
import 'package:mangayomi/eval/model/m_bridge.dart';
import 'package:mangayomi/modules/more/data_and_storage/providers/backup_decoder.dart';
import 'package:mangayomi/modules/more/data_and_storage/providers/backup_format.dart';
import 'package:mangayomi/modules/more/data_and_storage/providers/kotatsu_restore_service.dart';
import 'package:mangayomi/modules/more/data_and_storage/providers/mangayomi_restore_service.dart';
import 'package:mangayomi/modules/more/data_and_storage/providers/tachiyomi_restore_service.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'restore.g.dart';

/// Restores the backup at [path], replacing or merging into the library.
///
/// Throws when the restore fails, and leaves reporting it to the caller: the
/// restore flows announce the outcome themselves, so an error swallowed here
/// used to be followed by their success message.
@riverpod
Future<void> doRestore(
  Ref ref, {
  required String path,
  required BuildContext context,
  bool merge = false,
  Map<String, bool> categoryDecisions = const {},
  Map<String, int> sourceDecisions = const {},
  // Already-decoded/decrypted mangayomi-format backup, if the caller ran
  // decodeMangayomiBackup itself to preview it first. Skips re-decoding
  // (and re-prompting for a password) here.
  Map<String, dynamic>? decodedMangayomiBackup,
  // GLITCH
}) async {
  // Without this, doRestore is autoDispose with only the calling widget's
  // watch keeping it alive — if that widget unmounts mid-restore (dialog
  // closes, screen pops), the provider gets disposed mid-flight and every
  // ref use below throws UnmountedRefException.
  final keepAliveLink = ref.keepAlive();
  // Yield once first: doRestore is itself a provider, and mutating another
  // provider synchronously before its first await counts as modifying it
  // "during initialization", which Riverpod forbids. A microtask (not a
  // real delay) so no frame runs in between — a real delay let the busy
  // dialog close and unmount this autoDispose provider's context first.
  await Future<void>.value();
  // GLITCH
  BackgroundWork.begin(BackgroundWorkKind.restore);
  try {
    // Zip filenames aren't encrypted even when file content is, so this
    // initial pass (no password) is always enough to list files and
    // determine backup type. Password resolution only happens below, and
    // only for the mangayomi format, right before reading file *content*.
    final probeStream = InputFileStream(path);
    final Archive archive;
    try {
      archive = ZipDecoder().decodeStream(probeStream);
    } finally {
      probeStream.close();
    }
    final backupType = checkBackupType(path, archive);
    switch (backupType) {
      case BackupType.mangayomi:
        if (!context.mounted) return;
        final backup =
            decodedMangayomiBackup ??
            await decodeMangayomiBackup(path, context);
        await pauseLiveSyncForRestoreGlitch(ref); // GLITCH
        final restoreProvider = restoreBackupProvider(
          backup,
          merge: merge,
          categoryDecisions: categoryDecisions,
          sourceDecisions: sourceDecisions,
        );
        // Listened to so the auto-dispose sub-provider lives until we're done.
        ref.listen(restoreProvider, (_, _) {}, onError: (_, _) {});
        await ref.read(restoreProvider.future);
        break;
      case BackupType.kotatsu:
        await pauseLiveSyncForRestoreGlitch(ref); // GLITCH
        final restoreProvider = restoreKotatsuBackupProvider(archive);
        ref.listen(restoreProvider, (_, _) {}, onError: (_, _) {});
        await ref.read(restoreProvider.future);
        break;
      case BackupType.mihon:
      case BackupType.aniyomi:
      case BackupType.neko:
        await pauseLiveSyncForRestoreGlitch(ref); // GLITCH
        final restoreProvider = restoreTachiBkBackupProvider(
          path,
          backupType,
          merge: merge,
          categoryDecisions: categoryDecisions,
          sourceDecisions: sourceDecisions,
        );
        ref.listen(restoreProvider, (_, _) {}, onError: (_, _) {});
        await ref.read(restoreProvider.future);
        break;
      default:
    }
    if (backupType != BackupType.unknown) {
      showBotToast("Backup restored!");
      // GLITCH
    } else {
      showBotToast("Backup Type not supported!");
    }
  } finally {
    BackgroundWork.end(BackgroundWorkKind.restore);
    Timer.run(keepAliveLink.close); // GLITCH
  }
}

void showBotToast(String text) {
  botToast(text, second: 5);
}

@riverpod
Future<void> restoreBackup(
  Ref ref,
  Map<String, dynamic> backup, {
  bool full = true,
  bool merge = false,
  Map<String, bool> categoryDecisions = const {},
  Map<String, int> sourceDecisions = const {},
}) async {
  await MangayomiRestoreService.restore(
    ref,
    backup,
    full: full,
    merge: merge,
    categoryDecisions: categoryDecisions,
    sourceDecisions: sourceDecisions,
  );
  await restoreGlitchSettingsGlitch(ref, backup); // GLITCH
}

@riverpod
Future<void> restoreKotatsuBackup(Ref ref, Archive archive) async {
  await KotatsuRestoreService.restore(ref, archive);
}

@riverpod
Future<void> restoreTachiBkBackup(
  Ref ref,
  String path,
  BackupType bkType, {
  bool merge = false,
  Map<String, bool> categoryDecisions = const {},
  Map<String, int> sourceDecisions = const {},
}) async {
  await TachiyomiRestoreService.restore(
    ref,
    path,
    bkType,
    merge: merge,
    categoryDecisions: categoryDecisions,
    sourceDecisions: sourceDecisions,
  );
}
