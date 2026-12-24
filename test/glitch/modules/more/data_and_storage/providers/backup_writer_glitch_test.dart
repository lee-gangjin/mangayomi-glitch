import 'dart:convert';
import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/eval/model/source_preference.dart';
import 'package:mangayomi/glitch/modules/more/data_and_storage/providers/extensions_backup_glitch.dart';
import 'package:mangayomi/models/backup_password_fallback.dart';
import 'package:mangayomi/models/category.dart';
import 'package:mangayomi/models/changed.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/custom_button.dart';
import 'package:mangayomi/models/download.dart';
import 'package:mangayomi/models/history.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/models/sync_preference.dart';
import 'package:mangayomi/models/track.dart';
import 'package:mangayomi/models/track_preference.dart';
import 'package:mangayomi/models/tracker_library_cache.dart';
import 'package:mangayomi/models/update.dart';
import 'package:mangayomi/modules/more/data_and_storage/providers/backup.dart';
import 'package:mangayomi/repositories/category_repository.dart';
import 'package:mangayomi/repositories/chapter_repository.dart';
import 'package:mangayomi/repositories/custom_button_repository.dart';
import 'package:mangayomi/repositories/db.dart';
import 'package:mangayomi/repositories/download_repository.dart';
import 'package:mangayomi/repositories/history_repository.dart';
import 'package:mangayomi/repositories/manga_repository.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:mangayomi/repositories/source_preference_repository.dart';
import 'package:mangayomi/repositories/source_repository.dart';
import 'package:mangayomi/repositories/track_repository.dart';
import 'package:mangayomi/repositories/update_repository.dart';
import 'package:mangayomi/services/backup_password_storage.dart';

String _whole(List<int> list, String? secret) {
  final datas = <String, dynamic>{'version': '2'};
  List<Map<String, dynamic>> all<T>(
    List<T> rows,
    Map<String, dynamic> Function(T) encode,
  ) => rows.map(encode).toList();
  if (list.contains(0)) {
    datas['manga'] = all(mangaRepository.getFavorites(), (e) => e.toJson());
  }
  if (list.contains(1)) {
    datas['categories'] = all(categoryRepository.getAll(), (e) => e.toJson());
  }
  if (list.contains(2)) {
    datas['chapters'] = all(chapterRepository.getAll(), (e) => e.toJson());
    datas['downloads'] = all(downloadRepository.getAll(), (e) => e.toJson());
  }
  if (list.contains(3)) {
    datas['tracks'] = all(trackRepository.getAll(), (e) => e.toJson());
  }
  if (list.contains(4)) {
    datas['history'] = all(historyRepository.getAll(), (e) => e.toJson());
  }
  if (list.contains(5)) {
    datas['updates'] = all(updateRepository.getAll(), (e) => e.toJson());
  }
  if (list.contains(6)) {
    datas['settings'] = all(settingsRepository.getAll(), (e) => e.toJson());
    datas['glitch'] = const <String, String>{};
  } else {
    datas['settings'] = [Settings().toJson()];
  }
  if (list.contains(7)) {
    datas['extensions_preferences'] = all(
      sourcePreferenceRepository.getAll(),
      (e) => e.toJson(),
    );
  }
  if (list.contains(8)) {
    datas['trackPreferences'] = all(
      trackRepository.getAllPreferences(),
      (e) => e.toJson(),
    );
  }
  if (list.contains(9)) {
    datas['extensions'] = all(sourceRepository.getAll(), (e) => e.toJson());
    datas['extension_repositories'] = backupExtensionRepositoriesGlitch(
      settingsRepository.current,
    );
  }
  if (list.contains(10)) {
    datas['customButtons'] = all(
      customButtonRepository.getAll(),
      (e) => e.toJson(),
    );
  }
  if (secret != null) datas['backupEncryptionPassword'] = secret;
  return jsonEncode(datas);
}

void main() {
  late Directory directory;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final overrides = HttpOverrides.current;
    HttpOverrides.global = null;
    try {
      await Isar.initializeIsarCore(download: true);
    } finally {
      HttpOverrides.global = overrides;
    }
  });

  setUp(() async {
    directory = Directory.systemTemp.createTempSync('backup_writer_glitch');
    isar = await Isar.open(
      [
        MangaSchema,
        ChangedPartSchema,
        ChapterSchema,
        CategorySchema,
        CustomButtonSchema,
        UpdateSchema,
        HistorySchema,
        DownloadSchema,
        SourceSchema,
        SettingsSchema,
        TrackPreferenceSchema,
        TrackSchema,
        SyncPreferenceSchema,
        SourcePreferenceSchema,
        SourcePreferenceStringValueSchema,
        BackupPasswordFallbackSchema,
        TrackerLibraryCacheSchema,
      ],
      directory: directory.path,
      name: 'backup_writer_glitch_${directory.path.hashCode}',
    );
    isar.writeTxnSync(() {
      isar.settings.putSync(
        Settings(
          mangaExtensionsRepo: [Repo(jsonUrl: 'https://one.example/i.json')],
        ),
      );
      for (var i = 0; i < 80; i++) {
        isar.mangas.putSync(
          Manga(
            source: 's',
            author: null,
            artist: null,
            genre: const ['a', '"b"'],
            imageUrl: null,
            lang: 'ko',
            link: '/w/$i',
            name: 'work "$i" \u{1F600}\n',
            status: Status.ongoing,
            description: null,
            sourceId: 1,
            favorite: i % 3 != 0,
            itemType: ItemType.values[(79 - i) % 3],
            customCoverImage: i == 4 ? [1, 2, 3] : null,
          ),
        );
        isar.chapters.putSync(
          Chapter(mangaId: 1, name: 'chapter $i', url: '/c/$i'),
        );
      }
      isar.categorys.putSync(Category(name: 'c', forItemType: ItemType.manga));
      isar.downloads.putSync(
        Download(
          succeeded: 2,
          failed: 0,
          total: 2,
          isDownload: false,
          isStartDownload: false,
        ),
      );
      isar.tracks.putSync(
        Track(mangaId: 1, syncId: 2, status: TrackStatus.reading),
      );
      isar.historys.putSync(
        History(itemType: ItemType.manga, chapterId: 1, mangaId: 1, date: '42'),
      );
      isar.updates.putSync(Update(mangaId: 1, chapterName: 'u', date: '43'));
      isar.sourcePreferences.putSync(
        SourcePreference(sourceId: 1, key: 'k')..id = 1,
      );
      isar.trackPreferences.putSync(TrackPreference(syncId: 2, username: 'n'));
      isar.sources.putSync(Source(id: 1, name: 'extension'));
      isar.customButtons.putSync(
        CustomButton(title: 'button', codePress: 'p', pos: 0),
      );
    });
  });

  tearDown(() async {
    await isar.close(deleteFromDisk: true);
    if (directory.existsSync()) directory.deleteSync(recursive: true);
  });

  Future<String> written(List<int> list, {String? password}) async {
    final path = await writeMangayomiBackupZip(
      list: list,
      directory: directory.path,
    );
    final input = InputFileStream(path);
    final archive = ZipDecoder().decodeStream(
      input,
      password: password,
      verify: true,
    );
    final file = archive.files.single;
    expect(file.name, endsWith('.backup.db'));
    expect(path, endsWith('.backup'));
    final text = utf8.decode(file.content as List<int>);
    await input.close();
    return text;
  }

  test('the backup text is the whole library encoded at once', () async {
    const every = [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10];
    expect(await written(every), _whole(every, null));
    expect(await written(const [0]), _whole(const [0], null));
    expect(await written(const [2, 9]), _whole(const [2, 9], null));
    expect(await written(const []), _whole(const [], null));
  });

  test('an encrypted backup holds the same text and its password', () async {
    isar.writeTxnSync(
      () => isar.settings.putSync(
        settingsRepository.current..backupEncryptionEnabled = true,
      ),
    );
    await BackupPasswordStorage.savePlaintextFallback('pass "word"');
    const every = [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10];
    expect(
      await written(every, password: 'pass "word"'),
      _whole(every, 'pass "word"'),
    );
  });
}
