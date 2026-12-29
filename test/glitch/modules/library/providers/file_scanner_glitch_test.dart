import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/modules/library/providers/file_scanner.dart';
import 'package:mangayomi/repositories/db.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

class _Paths extends PathProviderPlatform {
  _Paths(this.path);
  final String path;
  @override
  Future<String?> getApplicationDocumentsPath() async => path;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'rescans keep separate roots, existing chapters and unrelated titles',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'local-scan-glitch-',
      );
      final previousPaths = PathProviderPlatform.instance;
      PathProviderPlatform.instance = _Paths(directory.path);
      final overrides = HttpOverrides.current;
      HttpOverrides.global = null;
      try {
        await Isar.initializeIsarCore(download: true);
      } finally {
        HttpOverrides.global = overrides;
      }
      isar = await Isar.open(
        [MangaSchema, ChapterSchema, SettingsSchema, SourceSchema],
        directory: directory.path,
        name: 'local_scan',
      );
      final container = ProviderContainer();
      try {
        final customPath = '${directory.path}/custom';
        isar.writeTxnSync(() {
          isar.settings.putSync(
            Settings()
              ..namedLocalFolders = [
                LocalFolder(name: 'extra', path: customPath),
              ],
          );
          isar.mangas.putSync(
            Manga(
              name: 'Unrelated',
              author: '',
              artist: '',
              genre: [],
              imageUrl: '',
              lang: '',
              status: Status.unknown,
              description: '',
              sourceId: null,
              source: 'local',
              link: 'absent/Unrelated',
              isLocalArchive: true,
              itemType: ItemType.anime,
            ),
          );
        });
        for (final root in ['${directory.path}/Mangayomi/local', customPath]) {
          final file = File('$root/Same title/Episode 1.mp4');
          await file.parent.create(recursive: true);
          await file.writeAsBytes([0]);
        }
        await container.read(scanLocalLibraryProvider.future);
        expect(isar.mangas.countSync(), 3);
        final chapters = isar.chapters.where().findAllSync();
        expect(chapters.map((chapter) => chapter.archivePath).toSet(), {
          'local/Same title/Episode 1.mp4',
          'extra/Same title/Episode 1.mp4',
        });
        expect(
          chapters.map((chapter) => chapter.mangaId).toSet(),
          hasLength(2),
        );
        for (final chapter in chapters) {
          expect(chapter.manga.value?.id, chapter.mangaId);
        }
        isar.writeTxnSync(
          () => isar.chapters.putSync(chapters.first..isRead = true),
        );
        await container.refresh(scanLocalLibraryProvider.future);
        expect(isar.mangas.countSync(), 3);
        expect(isar.chapters.countSync(), 2);
        expect(isar.chapters.getSync(chapters.first.id!)!.isRead, isTrue);
      } finally {
        container.dispose();
        settingsRepository.forget();
        await isar.close();
        PathProviderPlatform.instance = previousPaths;
        await directory.delete(recursive: true);
      }
    },
  );
}
