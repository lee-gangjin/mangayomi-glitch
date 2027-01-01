import 'dart:convert';
import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/models/category.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/download.dart';
import 'package:mangayomi/models/history.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/services/live_sync/backup_glitch.dart';

void main() {
  test('paged backup preserves all rows, settings and encryption', () async {
    await Isar.initializeIsarCore(download: true);
    final directory = await Directory.systemTemp.createTemp('sync-backup');
    final db = await Isar.open([
      MangaSchema,
      ChapterSchema,
      DownloadSchema,
      HistorySchema,
      CategorySchema,
      SettingsSchema,
      SourceSchema,
    ], directory: directory.path);
    addTearDown(() async {
      await db.close();
      await directory.delete(recursive: true);
    });
    const count = int.fromEnvironment(
      'LIVE_SYNC_BACKUP_CHAPTERS',
      defaultValue: 1000,
    );
    for (var start = 0; start < count; start += 32) {
      db.writeTxnSync(() {
        for (var i = start; i < start + 32 && i < count; i++) {
          db.chapters.putSync(
            Chapter(
              mangaId: 1,
              name: 'chapter-$i',
              url: 'https://example.com/${List.filled(256, 'x').join()}/$i',
            ),
          );
        }
      });
    }
    db.writeTxnSync(() {
      db.categorys.putSync(
        Category(name: 'Saved category', forItemType: ItemType.manga),
      );
      db.historys.putSync(
        History(itemType: ItemType.manga, chapterId: 1, mangaId: 1, date: '42'),
      );
      db.downloads.putSync(
        Download(
          succeeded: 2,
          failed: 0,
          total: 2,
          isDownload: false,
          isStartDownload: false,
        ),
      );
      for (final favorite in [false, true]) {
        db.mangas.putSync(
          Manga(
            source: null,
            author: null,
            artist: null,
            genre: null,
            imageUrl: null,
            lang: null,
            link: null,
            name: 'work-$favorite',
            status: Status.ongoing,
            description: null,
            sourceId: null,
            favorite: favorite,
          ),
        );
      }
    });
    for (final encrypted in [false, true]) {
      db.writeTxnSync(
        () => db.settings.putSync(
          Settings()
            ..id = 227
            ..backupEncryptionEnabled = encrypted,
        ),
      );
      final before = ProcessInfo.currentRss;
      final path = await writeLiveSyncBackupGlitch(
        db,
        directory.path,
        glitchSettings: {'glitch_player_input.json': '{"seekSeconds":17}'},
        password: () async => 'test-backup-password',
      );
      final after = ProcessInfo.currentRss;
      // ignore: avoid_print
      print(
        'BACKUP_MEMORY chapters=$count encrypted=$encrypted rss_before=$before rss_after=$after max_rss=${ProcessInfo.maxRss}',
      );
      final input = InputFileStream(path);
      final archive = ZipDecoder().decodeStream(
        input,
        password: encrypted ? 'test-backup-password' : null,
        verify: true,
      );
      final data = jsonDecode(utf8.decode(archive.first.content));
      expect(data['version'], '2');
      expect(data['manga'], hasLength(1));
      expect(data['manga'].single['name'], 'work-true');
      expect(data['categories'].single['name'], 'Saved category');
      expect(data['history'].single['date'], '42');
      expect(data['downloads'].single['succeeded'], 2);
      expect(data['chapters'], hasLength(count));
      expect(data['chapters'].first['name'], 'chapter-0');
      expect(data['chapters'].last['name'], 'chapter-${count - 1}');
      expect(data['glitch']['glitch_player_input.json'], '{"seekSeconds":17}');
      if (encrypted) {
        expect(data['backupEncryptionPassword'], 'test-backup-password');
      }
      await input.close();
    }
    await expectLater(
      writeLiveSyncBackupGlitch(
        db,
        directory.path,
        glitchSettings: {},
        password: () async => null,
      ),
      throwsStateError,
    );
    expect(
      directory.listSync().where(
        (f) => f.path.endsWith('.tmp') || f.path.endsWith('.backup.db'),
      ),
      isEmpty,
    );
  }, timeout: const Timeout(Duration(minutes: 5)));

  test(
    'cleanup keeps three recent automatic backups and unrelated files',
    () async {
      final directory = await Directory.systemTemp.createTemp('sync-retention');
      addTearDown(() => directory.delete(recursive: true));
      for (final name in [
        'live_sync_1.backup',
        'live_sync_2.backup',
        'live_sync_3.backup',
        'live_sync_4.backup',
        'manual.backup',
        'mangayomi_old.backup',
      ]) {
        await File('${directory.path}/$name').writeAsString('backup');
      }
      await pruneLiveSyncBackupsGlitch('${directory.path}/live_sync_4.backup');
      expect(File('${directory.path}/live_sync_1.backup').existsSync(), false);
      expect(directory.listSync(), hasLength(5));
    },
  );
}
