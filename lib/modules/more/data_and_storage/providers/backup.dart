import 'package:mangayomi/glitch/modules/more/data_and_storage/providers/extensions_backup_glitch.dart'; // GLITCH
import 'package:mangayomi/glitch/modules/more/data_and_storage/providers/glitch_settings_backup_glitch.dart'; // GLITCH
import 'package:mangayomi/glitch/services/live_sync/backup_glitch.dart'; // GLITCH
import 'dart:io';
import 'dart:isolate';

import 'package:archive/archive_io.dart';
import 'package:mangayomi/eval/model/m_bridge.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mangayomi/modules/more/data_and_storage/providers/backup_compression.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/repositories/db.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:mangayomi/services/backup_password_storage.dart';
import 'package:mangayomi/utils/error_toast.dart';
import 'package:mangayomi/utils/share.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:share_plus/share_plus.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shiori/shiori.dart';
part 'backup.g.dart';

@riverpod
Future<void> doBackUp(
  Ref ref, {
  required List<int> list,
  required String path,
  required BuildContext? context,
}) async {
  final compression = ref.read(backupCompressionLevelProvider);
  final compressionLevel = compression.clamp(0, 9).toInt();
  try {
    final zipPath = await writeMangayomiBackupZip(
      list: list,
      directory: path,
      compressionLevel: compressionLevel,
    );
    if (context != null && context.mounted) {
      // The share button outlives the dialog this context belongs to, so
      // everything it needs is read before the dialog closes.
      final l10n = context.l10n;
      final box = context.findRenderObject() as RenderBox?;
      final origin = box == null
          ? null
          : box.localToGlobal(Offset.zero) & box.size;
      Navigator.pop(context);
      botToast(
        "Backup created!",
        tone: ShioriToastTone.success,
        second: 5,
        actions: [
          // The button used to be hidden on Linux, where share_plus throws on
          // a file. shareOrCopy answers there with the backup's path on the
          // clipboard, which is the thing a Linux user wanted from it anyway.
          ShioriToastAction(l10n.share, () {
            shareOrCopy(
              ShareParams(
                files: [XFile(zipPath)],
                subject: p.basename(zipPath),
                title: l10n.share_backup_file,
                sharePositionOrigin: origin,
              ),
            );
          }),
        ],
      );
    }
  } catch (e) {
    if (context?.mounted ?? false) {
      botToast(
        "Backup failed: $e",
        tone: ShioriToastTone.error,
        second: 7,
        maxLines: 3,
      );
    }
  }
}

Future<String> writeMangayomiBackupZip({
  required List<int> list,
  required String directory,
  int compressionLevel = 6,
  bool encrypt = true,
  @visibleForTesting
  ZipFileEncoder Function({String? password})? zipEncoderFactory,
}) async {
  String? encryptionPassword;
  if (encrypt &&
      (settingsRepository.currentOrNull?.backupEncryptionEnabled ?? false)) {
    encryptionPassword = await BackupPasswordStorage.get();
    if (encryptionPassword == null) {
      throw Exception(
        'Backup encryption is enabled but no password is set. '
        'Re-enter it in Data and Storage settings.',
      );
    }
  }
  final regExp = RegExp(r'[^a-zA-Z0-9 .()\-\s]');
  final name =
      'mangayomi_${DateTime.now().toString().replaceAll(regExp, '_').replaceAll(' ', '_')}';
  final backupFilePath = p.join(directory, "$name.backup.db");
  final file = File(backupFilePath);
  final zipPath = p.join(directory, "$name.backup");
  final zipFile = File(zipPath);
  var completed = false;

  try {
    await writeBackupJsonGlitch( // GLITCH
      isar,
      file,
      list,
      glitchSettings: (list.contains(6) || list.contains(8))
          ? await backupGlitchSettingsGlitch(
              getApplicationSupportDirectory,
              list.contains(6),
              list.contains(8),
            )
          : const {},
      repositories: list.contains(9)
          ? backupExtensionRepositoriesGlitch(settingsRepository.current)
          : null,
      secret: encryptionPassword,
    );
    if (zipEncoderFactory != null) {
      await zipBackupGlitch( // GLITCH
        zipEncoderFactory(password: encryptionPassword),
        backupFilePath,
        zipPath,
        compressionLevel,
      );
    } else {
      await Isolate.run(
        () => zipBackupGlitch( // GLITCH
          ZipFileEncoder(password: encryptionPassword),
          backupFilePath,
          zipPath,
          compressionLevel,
        ),
      );
    }
    completed = true;
  } finally {
    if (!completed) {
      try {
        if (await zipFile.exists()) await zipFile.delete();
      } catch (e, st) {
        recordError(e, stack: st, source: 'backup cleanup');
      }
    }
    try {
      if (await file.exists()) await file.delete();
    } catch (e, st) {
      recordError(e, stack: st, source: 'backup cleanup');
    }
  }
  return zipPath;
}
