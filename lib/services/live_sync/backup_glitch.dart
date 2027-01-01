import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:archive/archive_io.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/eval/model/source_preference.dart';
import 'package:mangayomi/models/category.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/custom_button.dart';
import 'package:mangayomi/models/download.dart';
import 'package:mangayomi/models/history.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/models/track.dart';
import 'package:mangayomi/models/track_preference.dart';
import 'package:mangayomi/models/update.dart';
import 'package:mangayomi/services/backup_password_storage.dart';
import 'package:mangayomi/utils/error_toast.dart';
import 'package:mangayomi/utils/platform_utils.dart';

Future<void> writeBackupJsonGlitch(
  Isar db,
  File file,
  List<int> list, {
  required Map<String, String> glitchSettings,
  Map<String, dynamic>? repositories,
  String? secret,
}) async {
  final output = await file.open(mode: FileMode.write);
  try {
    await output.writeString('{"version":"2"');
    Future<void> rows<T>(
      String key,
      IsarCollection<T> of,
      List<int> ids,
      Map<String, dynamic> Function(T) encode,
    ) async {
      await output.writeString(',"$key":[');
      var first = true;
      for (var at = 0; at < ids.length; at += 32) {
        final batch = StringBuffer();
        for (final value in of.getAllSync(
          ids.sublist(at, min(at + 32, ids.length)),
        )) {
          if (value == null) continue;
          batch.write('${first ? '' : ','}${jsonEncode(encode(value))}');
          first = false;
        }
        await output.writeString(batch.toString());
      }
      await output.writeString(']');
    }

    if (list.contains(0)) {
      await rows(
        'manga',
        db.mangas,
        db.mangas
            .where()
            .favoriteEqualToAnyItemType(true)
            .idProperty()
            .findAllSync(),
        (v) => v.toJson(),
      );
    }
    if (list.contains(1)) {
      await rows(
        'categories',
        db.categorys,
        db.categorys.where().idProperty().findAllSync(),
        (v) => v.toJson(),
      );
    }
    if (list.contains(2)) {
      await rows(
        'chapters',
        db.chapters,
        db.chapters.where().idProperty().findAllSync(),
        (v) => v.toJson(),
      );
      await rows(
        'downloads',
        db.downloads,
        db.downloads.where().idProperty().findAllSync(),
        (v) => v.toJson(),
      );
    }
    if (list.contains(3)) {
      await rows(
        'tracks',
        db.tracks,
        db.tracks.where().idProperty().findAllSync(),
        (v) => v.toJson(),
      );
    }
    if (list.contains(4)) {
      await rows(
        'history',
        db.historys,
        db.historys.where().idProperty().findAllSync(),
        (v) => v.toJson(),
      );
    }
    if (list.contains(5)) {
      await rows(
        'updates',
        db.updates,
        db.updates.where().idProperty().findAllSync(),
        (v) => v.toJson(),
      );
    }
    if (list.contains(6)) {
      await rows(
        'settings',
        db.settings,
        db.settings.where().idProperty().findAllSync(),
        (v) => v.toJson(),
      );
    } else {
      final settings = Settings()..themeIsDark = isTv;
      await output.writeString(',"settings":${jsonEncode([settings])}');
    }
    if (list.contains(6) || glitchSettings.isNotEmpty) {
      await output.writeString(',"glitch":${jsonEncode(glitchSettings)}');
    }
    if (list.contains(7)) {
      var ids = const <int>[];
      try {
        ids = db.sourcePreferences.where().idProperty().findAllSync();
      } catch (error, stackTrace) {
        recordError(
          error,
          stack: stackTrace,
          source: 'source_preference_repository',
        );
      }
      await rows(
        'extensions_preferences',
        db.sourcePreferences,
        ids,
        (v) => v.toJson(),
      );
    }
    if (list.contains(8)) {
      await rows(
        'trackPreferences',
        db.trackPreferences,
        db.trackPreferences.where().syncIdProperty().findAllSync(),
        (v) => v.toJson(),
      );
    }
    if (list.contains(9)) {
      await rows(
        'extensions',
        db.sources,
        db.sources.where().idProperty().findAllSync(),
        (v) => v.toJson(),
      );
      await output.writeString(
        ',"extension_repositories":${jsonEncode(repositories)}',
      );
    }
    if (list.contains(10)) {
      await rows(
        'customButtons',
        db.customButtons,
        db.customButtons.where().idProperty().findAllSync(),
        (v) => v.toJson(),
      );
    }
    if (secret != null) {
      await output.writeString(
        ',"backupEncryptionPassword":${jsonEncode(secret)}',
      );
    }
    await output.writeString('}');
    await output.flush();
  } finally {
    await output.close();
  }
}

Future<void> zipBackupGlitch(
  ZipFileEncoder encoder,
  String json,
  String zip,
  int level,
) async {
  encoder.create(zip, level: level);
  try {
    await encoder.addFile(File(json));
  } catch (_) {
    try {
      await encoder.close();
      // ignore: empty_catches
    } catch (_) {}
    rethrow;
  }
  await encoder.close();
}

Future<String> writeLiveSyncBackupGlitch(
  Isar db,
  String directory, {
  required Map<String, String> glitchSettings,
  Future<String?> Function() password = BackupPasswordStorage.get,
}) async {
  final encrypted = db.settings.getSync(227)?.backupEncryptionEnabled ?? false;
  final secret = encrypted ? await password() : null;
  if (encrypted && secret == null) {
    throw StateError('Backup encryption password is unavailable');
  }
  await Directory(directory).create(recursive: true);
  final name = 'live_sync_${DateTime.now().microsecondsSinceEpoch}';
  final json = File('$directory/$name.backup.db');
  final pending = File('$directory/$name.backup.tmp');
  final result = File('$directory/$name.backup');
  try {
    await writeBackupJsonGlitch(
      db,
      json,
      const [0, 1, 2, 4, 6],
      glitchSettings: glitchSettings,
      secret: secret,
    );
    await zipBackupGlitch(
      ZipFileEncoder(password: secret),
      json.path,
      pending.path,
      1,
    );
    await pending.rename(result.path);
    return result.path;
  } finally {
    if (await json.exists()) await json.delete();
    if (await pending.exists()) await pending.delete();
  }
}

Future<void> pruneLiveSyncBackupsGlitch(String current) async {
  final backups = <File>[];
  await for (final entry in File(current).parent.list(followLinks: false)) {
    if (entry is File &&
        RegExp(r'^live_sync_\d+\.backup$')
            .hasMatch(entry.uri.pathSegments.last)) {
      backups.add(entry);
    }
  }
  backups.sort((a, b) => b.path.compareTo(a.path));
  for (final file in backups.skip(3)) {
    if (file.path != current) await file.delete();
  }
}
