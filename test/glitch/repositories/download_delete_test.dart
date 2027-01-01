import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/models/live_sync_record_glitch.dart';
import 'package:mangayomi/models/sync_chapter_alias_glitch.dart';
import 'package:mangayomi/models/category.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/download.dart';
import 'package:mangayomi/models/history.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/models/track.dart';
import 'package:mangayomi/models/update.dart';
import 'package:mangayomi/repositories/db.dart' as app;
import 'package:mangayomi/repositories/download_repository.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

class _Paths extends PathProviderPlatform {
  _Paths(this.root);
  final String root;
  @override
  Future<String?> getApplicationSupportPath() async => root;
}

void main() {
  test(
    'bulk queue removal preserves chapter rows and accepts missing IDs',
    () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      await Isar.initializeIsarCore(download: true);
      final directory = Directory.systemTemp.createTempSync('download_delete');
      final paths = PathProviderPlatform.instance;
      PathProviderPlatform.instance = _Paths(directory.path);
      final db = await Isar.open([
        MangaSchema,
        ChapterSchema,
        DownloadSchema,
        CategorySchema,
        HistorySchema,
        SettingsSchema,
        SourceSchema,
        TrackSchema,
        UpdateSchema,
        LiveSyncRecordGlitchSchema,
        SyncChapterAliasGlitchSchema,
      ], directory: directory.path);
      app.isar = db;
      try {
        db.writeTxnSync(() {
          db.mangas.putSync(
            Manga(
              id: 1,
              source: '',
              author: '',
              artist: '',
              genre: [],
              imageUrl: '',
              lang: '',
              link: '/1',
              name: 'Book',
              status: Status.unknown,
              description: '',
              sourceId: 1,
            ),
          );
          db.mangas.putSync(
            db.mangas.getSync(1)!
              ..id = 2
              ..itemType = ItemType.novel,
          );
          db.chapters.putAllSync([
            for (var i = 1; i <= 1027; i++)
              Chapter(
                id: i,
                mangaId: {512, 513, 1025, 1027}.contains(i) ? 2 : 1,
                name: '$i',
              ),
          ]);
        });
        for (final id in [512, 513, 1025, 1027]) {
          final file = File(
            '${directory.path}/glitch_novel_translations_v1/2/$id-cache.json',
          );
          await file.create(recursive: true);
          await file.writeAsString('preserved translation');
        }
        final ids = [for (var i = 1; i <= 1026; i++) i, 1];
        db.writeTxnSync(
          () => db.downloads.putAllSync([
            for (var i = 1; i <= 1025; i++)
              Download(
                id: i,
                succeeded: 0,
                failed: 0,
                total: 1,
                isDownload: false,
                isStartDownload: false,
              ),
          ]),
        );
        await downloadRepository.deleteAll(ids);
        expect(db.downloads.countSync(), 0);
        expect(db.chapters.countSync(), 1027);
        for (final id in [512, 513, 1025, 1027]) {
          expect(
            File(
              '${directory.path}/glitch_novel_translations_v1/2/$id-cache.json',
            ).existsSync(),
            id == 1027,
          );
        }
        await downloadRepository.deleteAll([]);
      } finally {
        PathProviderPlatform.instance = paths;
        await db.close(deleteFromDisk: true);
        directory.deleteSync(recursive: true);
      }
    },
  );
}
