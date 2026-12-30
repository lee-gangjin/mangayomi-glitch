import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/glitch/services/video_inputs_glitch.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/providers/storage_provider.dart';
import 'package:mangayomi/services/get_video_list.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import '../repositories/download_queue_database_glitch.dart';

class _Paths extends PathProviderPlatform {
  _Paths(this.path);
  final String path;
  @override
  Future<String> getApplicationDocumentsPath() async => path;
  @override
  Future<String> getApplicationSupportPath() async => path;
}

void main() {
  group('offline player', () {
    final database = DownloadQueueDatabaseGlitch();
    test(
      'reads ordered subtitles without sending Isar links to a worker',
      () async {
        final old = PathProviderPlatform.instance;
        addTearDown(() => PathProviderPlatform.instance = old);
        PathProviderPlatform.instance = _Paths(database.directory.path);
        final db = database.isar;
        db.writeTxnSync(() {
          db.mangas.putSync(
            Manga(
              id: 1,
              name: 'Series',
              author: '',
              artist: '',
              genre: const [],
              imageUrl: '',
              link: '',
              status: Status.ongoing,
              description: '',
              sourceId: 1,
              source: 'source',
              lang: 'en',
              itemType: ItemType.anime,
            ),
          );
          final chapter = Chapter(id: 1, mangaId: 1, name: 'Episode');
          db.chapters.putSync(chapter);
          chapter.manga.value = db.mangas.getSync(1);
          chapter.manga.saveSync();
        });
        final episode = db.chapters.getSync(1)!..manga.loadSync();
        final dir = (await StorageProvider().getMangaMainDirectory(episode))!;
        final subs = Directory('${dir.path}/Episode_subtitles')
          ..createSync(recursive: true);
        File('${dir.path}/Episode.mkv').writeAsStringSync('video');
        File('${subs.path}/a.ass').writeAsStringSync('subtitle');
        File('${subs.path}/b.srt').writeAsStringSync('subtitle');
        File('${subs.path}/.order-glitch.json')
            .writeAsStringSync('["b.srt","a.ass"]');
        final scope = ProviderContainer();
        addTearDown(scope.dispose);
        final result = await scope.read(
          getVideoListProvider(episode: episode).future,
        );
        expect(result.$2, isTrue);
        expect(result.$1.single.url, endsWith('/Episode.mkv'));
        expect(result.$1.single.subtitles!.map((s) => s.label), ['b', 'a']);
      },
    );
  });

  test(
    'offline tracks include the download and chapter folders once',
    () async {
      final root = await Directory.systemTemp.createTemp('offline-subs-');
      addTearDown(() => root.delete(recursive: true));
      final chapter = '${root.path}/Group_Episode_1';
      final downloaded = '${root.path}/Episode 1';
      for (final base in [chapter, downloaded]) {
        Directory('${base}_subtitles').createSync();
        File('${base}_subtitles/English.srt').writeAsStringSync('subtitle');
      }
      File('${chapter}_subtitles/Other.srt').writeAsStringSync('manual');
      File('${downloaded}_subtitles/Japanese.srt.part').createSync();
      final tracks = offlineSubtitlesGlitch(chapter, downloaded);
      expect(tracks.map((t) => t.label), ['English', 'Other']);
      expect(
        Uri.parse(tracks.first.file!).toFilePath(),
        '${downloaded}_subtitles/English.srt',
      );
      expect(offlineSubtitlesGlitch(chapter, null), hasLength(2));
      expect(offlineSubtitlesGlitch(downloaded, downloaded), hasLength(1));
    },
  );
}
