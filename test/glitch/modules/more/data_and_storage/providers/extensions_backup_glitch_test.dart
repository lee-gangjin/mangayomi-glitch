import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/eval/model/source_preference.dart';
import 'package:mangayomi/modules/more/data_and_storage/providers/extensions_backup_glitch.dart';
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
import 'package:mangayomi/models/sync_preference.dart';
import 'package:mangayomi/models/changed.dart';
import 'package:mangayomi/modules/more/data_and_storage/providers/backup.dart';
import 'package:mangayomi/modules/more/data_and_storage/providers/mangayomi_restore_service.dart';
import 'package:mangayomi/repositories/db.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:mangayomi/repositories/source_repository.dart';
import 'package:mangayomi/router/router.dart';

class _Location extends RouterCurrentLocationState {
  @override
  String? build() => null;
  @override
  void refresh() {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  late ProviderContainer container;
  final reference = Provider((ref) => ref);
  setUpAll(() async {
    final old = HttpOverrides.current;
    HttpOverrides.global = null;
    try {
      await Isar.initializeIsarCore(download: true);
    } finally {
      HttpOverrides.global = old;
    }
  });
  setUp(() async {
    directory = await Directory.systemTemp.createTemp('extension-backup');
    isar = await Isar.open(
      [
        SettingsSchema,
        SourceSchema,
        MangaSchema,
        ChapterSchema,
        CategorySchema,
        DownloadSchema,
        HistorySchema,
        UpdateSchema,
        CustomButtonSchema,
        TrackSchema,
        TrackPreferenceSchema,
        SourcePreferenceSchema,
        SourcePreferenceStringValueSchema,
        SyncPreferenceSchema,
        ChangedPartSchema,
      ],
      directory: directory.path,
      name: 'extensions_${directory.path.hashCode}',
    );
    isar.writeTxnSync(() => isar.settings.putSync(Settings()));
    container = ProviderContainer(
      overrides: [
        routerCurrentLocationStateProvider.overrideWith(_Location.new),
      ],
    );
  });
  tearDown(() async {
    container.dispose();
    await isar.close(deleteFromDisk: true);
    await directory.delete(recursive: true);
  });

  Source extension(int id, String code, {bool installed = true}) => Source(
    id: id,
    name: 'extension-$id',
    sourceCode: code,
    isAdded: installed,
    isActive: true,
    repo: Repo(jsonUrl: 'https://example.com/index.json'),
  );
  Future<void> restore(
    Map<String, dynamic> data, {
    bool merge = false,
    bool full = true,
  }) => MangayomiRestoreService.restore(
    container.read(reference),
    data,
    merge: merge,
    full: full,
  );

  test('default includes extensions without changing explicit selections', () {
    expect(backupOptionsGlitch(null), contains(9));
    expect(backupOptionsGlitch([0, 6]), [0, 6]);
  });

  test(
    'extension-only archive restores links and code without app settings',
    () async {
      final bytes = base64Encode([0, 97, 115, 109, 1, 0, 0, 0]);
      isar.writeTxnSync(() {
        isar.sources.putAllSync([
          extension(1, 'javascript code'),
          extension(2, bytes)..sourceCodeLanguage = SourceCodeLanguage.aidoku,
        ]);
        isar.settings.putSync(
          Settings(
            mangaExtensionsRepo: [
              Repo(jsonUrl: 'https://manga.example/index.json', hidden: true),
            ],
            animeExtensionsRepo: [
              Repo(jsonUrl: 'https://anime.example/index.json'),
            ],
            novelExtensionsRepo: [
              Repo(jsonUrl: 'https://novel.example/index.json'),
            ],
          ),
        );
      });
      final path = await writeMangayomiBackupZip(
        list: [9],
        directory: directory.path,
        encrypt: false,
      );
      final archive = ZipDecoder().decodeBytes(await File(path).readAsBytes());
      final backup = jsonDecode(
        utf8.decode(archive.files.single.content as List<int>),
      ) as Map<String, dynamic>;
      expect(backup['version'], '2');
      expect(
        (backup['settings'] as List).single['mangaExtensionsRepo'],
        isNull,
      );
      isar.writeTxnSync(() {
        isar.sources.clearSync();
        isar.settings.putSync(Settings());
      });
      await restore(backup);
      expect(sourceRepository.getById(1)!.sourceCode, 'javascript code');
      expect(sourceRepository.getById(2)!.sourceCode, bytes);
      expect(
        sourceRepository.getById(2)!.sourceCodeLanguage,
        SourceCodeLanguage.aidoku,
      );
      final settings = settingsRepository.current;
      expect(
        settings.mangaExtensionsRepo!.single.jsonUrl,
        'https://manga.example/index.json',
      );
      expect(settings.mangaExtensionsRepo!.single.hidden, isTrue);
      expect(
        settings.animeExtensionsRepo!.single.jsonUrl,
        'https://anime.example/index.json',
      );
      expect(
        settings.novelExtensionsRepo!.single.jsonUrl,
        'https://novel.example/index.json',
      );
    },
  );

  test('merge installs missing extensions and unions repositories without replacing installed code', () async {
    isar.writeTxnSync(() {
      isar.sources.putAllSync([
        extension(1, 'current'),
        extension(2, '', installed: false),
      ]);
      isar.settings.putSync(
        Settings(
          mangaExtensionsRepo: [
            Repo(name: 'current', jsonUrl: 'https://same', hidden: true),
          ],
        ),
      );
    });
    final data = <String, dynamic>{
      'version': '2',
      'extensions': [
        extension(1, 'older').toJson(),
        extension(2, 'installed').toJson(),
        extension(3, 'new').toJson(),
        extension(3, 'duplicate must not replace first').toJson(),
        extension(4, 'catalog only', installed: false).toJson(),
        extension(4, 'installed after catalog').toJson(),
      ],
      'extension_repositories': backupExtensionRepositoriesGlitch(
        Settings(
          mangaExtensionsRepo: [
            Repo(name: 'old', jsonUrl: 'https://same'),
            Repo(jsonUrl: 'https://new'),
          ],
        ),
      ),
    };
    await restore(data, merge: true);
    await restore(data, merge: true);
    expect(sourceRepository.getById(1)!.sourceCode, 'current');
    expect(sourceRepository.getById(2)!.sourceCode, 'installed');
    expect(sourceRepository.getById(2)!.isAdded, isTrue);
    expect(sourceRepository.getById(3)!.sourceCode, 'new');
    expect(sourceRepository.getById(4)!.sourceCode, 'installed after catalog');
    final repos = settingsRepository.current.mangaExtensionsRepo!;
    expect(repos.map((r) => r.jsonUrl), ['https://same', 'https://new']);
    expect(repos.first.hidden, isTrue);
  });

  test(
    'legacy links merge and library-only restore leaves extensions alone',
    () async {
      isar.writeTxnSync(() => isar.sources.putSync(extension(1, 'current')));
      final data = <String, dynamic>{
        'version': '2',
        'extensions': [extension(2, 'new').toJson()],
        'settings': [
          Settings(novelExtensionsRepo: [Repo(jsonUrl: 'https://legacy')])
              .toJson(),
        ],
      };
      await restore(data, full: false, merge: true);
      expect(sourceRepository.getById(2), isNull);
      expect(settingsRepository.current.novelExtensionsRepo, isNull);
      await restore(data, merge: true);
      expect(sourceRepository.getById(2)!.sourceCode, 'new');
      expect(
        settingsRepository.current.novelExtensionsRepo!.single.jsonUrl,
        'https://legacy',
      );
      await restore({'version': '2'});
      expect(sourceRepository.getById(1)!.sourceCode, 'current');
    },
  );

  test('malformed repository section rolls back extension changes', () async {
    final data = <String, dynamic>{
      'version': '2',
      'extensions': [extension(2, 'new').toJson()],
      'extension_repositories': {'mangaExtensionsRepo': 42},
    };
    await expectLater(restore(data, merge: true), throwsA(anything));
    expect(sourceRepository.getById(2), isNull);
  });
}
