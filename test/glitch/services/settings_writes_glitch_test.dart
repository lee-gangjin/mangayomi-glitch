import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:mangayomi/main.dart' as app;
import 'package:mangayomi/services/translate/page_translate_glitch.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/modules/manga/reader/upscale_glitch.dart';
import 'package:mangayomi/modules/more/settings/reader_settings_reset_glitch.dart';
import 'package:mangayomi/services/library_update_concurrency_glitch.dart';
import 'package:mangayomi/providers/detail_visibility.dart';

class DelayedStore extends LibraryUpdateConfigStoreGlitch {
  DelayedStore() : super(() async => Directory.systemTemp);
  final loaded = Completer<LibraryUpdateConfigGlitch>();
  final saved = <LibraryUpdateConfigGlitch>[];
  bool fail = false;
  @override
  Future<LibraryUpdateConfigGlitch> load() => loaded.future;
  @override
  Future<void> save(LibraryUpdateConfigGlitch config) async {
    if (fail) throw const FileSystemException('disk unavailable');
    saved.add(config);
  }
}

class _ResetPaths extends PathProviderPlatform {
  _ResetPaths(this.path);
  final String path;
  @override
  Future<String?> getApplicationSupportPath() async => path;
}

void main() {
  test('reader reset clears per-title settings and removes orphans while preserving global settings and progress', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final http = HttpOverrides.current;
    HttpOverrides.global = null;
    try {
      await Isar.initializeIsarCore(download: true);
    } finally {
      HttpOverrides.global = http;
    }
    final dir = Directory.systemTemp.createTempSync('reader-reset');
    final previous = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _ResetPaths(dir.path);
    final db = await Isar.open(
      [SettingsSchema, SourceSchema, MangaSchema, ChapterSchema],
      directory: dir.path,
      name: 'reader_reset',
    );
    app.isar = db;
    final container = ProviderContainer(
      overrides: [
        availableMangaUpscaleModesProviderGlitch.overrideWith(
          (ref) => MangaUpscaleModeGlitch.local,
        ),
      ],
    );
    addTearDown(() async {
      container.dispose();
      PathProviderPlatform.instance = previous;
      await db.close(deleteFromDisk: true);
      dir.deleteSync(recursive: true);
    });
    final settings = Settings()
      ..personalReaderModeList = [PersonalReaderMode(mangaId: 1)]
      ..personalPageModeList = [PersonalPageMode(mangaId: 2)]
      ..autoScrollPages = [AutoScrollPages(mangaId: 3)]
      ..defaultPlayBackSpeed = 1.75
      ..novelFontSize = 28
      ..sortChapterList = [SortChapter(mangaId: 2, reverse: true)]
      ..chapterPageIndexList = [ChapterPageIndex()..chapterId = 10];
    final before = settings.toJson();
    final chapter = Chapter(
      id: 10,
      mangaId: 2,
      name: 'episode',
      lastPageRead: '12000',
      isBookmarked: true,
    );
    db.writeTxnSync(() {
      db.mangas.putSync(
        Manga(
          id: 1,
          source: null,
          author: null,
          artist: null,
          genre: null,
          imageUrl: null,
          lang: null,
          link: '/live',
          name: 'Live series',
          status: Status.unknown,
          description: null,
          sourceId: null,
        ),
      );
      db.settings.putSync(settings);
      db.chapters.putSync(chapter);
    });
    await container.read(mangaUpscaleProviderGlitch.future);
    await container
        .read(mangaUpscaleProviderGlitch.notifier)
        .set(MangaUpscaleModeGlitch.realcugan);
    for (final id in [1, 2]) {
      await container
          .read(pageTranslateOverrideProviderGlitch(id).notifier)
          .set(const PageTranslateSettingGlitch(enabled: true));
      await container.read(mangaUpscaleOverrideProviderGlitch(id).future);
      await container
          .read(mangaUpscaleOverrideProviderGlitch(id).notifier)
          .set(MangaUpscaleModeGlitch.off);
    }
    final pending = container
        .read(mangaUpscaleOverrideProviderGlitch(1).notifier)
        .set(MangaUpscaleModeGlitch.waifu2x);
    await resetIndividualReaderSettingsGlitch();
    await pending;
    container.invalidate(mangaUpscaleOverrideProviderGlitch);
    container.invalidate(pageTranslateOverrideProviderGlitch);
    expect(
      await container.read(mangaUpscaleOverrideProviderGlitch(1).future),
      isNull,
    );
    expect(
      await container.read(pageTranslateOverrideProviderGlitch(1).future),
      isNull,
    );
    await container.read(extensionMangaUpscaleProviderGlitch.future);
    expect(
      container.read(effectiveMangaUpscaleProviderGlitch(1)).asData?.value,
      MangaUpscaleModeGlitch.realcugan,
    );
    expect(
      await container.read(mangaUpscaleOverrideProviderGlitch(2).future),
      isNull,
    );
    expect(
      await container.read(pageTranslateOverrideProviderGlitch(2).future),
      isNull,
    );
    final after = db.settings.getSync(227)!.toJson();
    for (final key in [
      'personalReaderModeList',
      'personalPageModeList',
      'autoScrollPages',
    ]) {
      expect(after[key], isEmpty);
      before.remove(key);
      after.remove(key);
    }
    before.remove('updatedAt');
    after.remove('updatedAt');
    expect(after, before);
    expect(db.chapters.getSync(10)!.toJson(), chapter.toJson());
    for (final name in [
      'glitch_manga_upscale_overrides',
      pageTranslateOverridesDirGlitch,
    ]) {
      expect(File('${dir.path}/$name/1').existsSync(), isTrue);
      expect(File('${dir.path}/$name/2').existsSync(), isFalse);
    }
    expect(
      File('${dir.path}/glitch_manga_upscale').readAsStringSync(),
      'realcugan',
    );
    await resetIndividualReaderSettingsGlitch();
  });
  test('initial load precedes queued writes; failed writes preserve committed state', () async {
    final store = DelayedStore();
    final c = ProviderContainer(
      overrides: [
        availableMangaUpscaleModesProviderGlitch.overrideWith(
          (ref) => MangaUpscaleModeGlitch.local,
        ),
        libraryUpdateConfigGlitchProvider.overrideWith(
          () => LibraryUpdateConfigNotifierGlitch(store),
        ),
      ],
    );
    addTearDown(c.dispose);
    c.listen(libraryUpdateConfigGlitchProvider, (_, _) {});
    final n = c.read(libraryUpdateConfigGlitchProvider.notifier);
    final first = n.update(const LibraryUpdateConfigGlitch(concurrency: 5));
    final second = n.update(const LibraryUpdateConfigGlitch(concurrency: 4));
    store.loaded.complete(const LibraryUpdateConfigGlitch(concurrency: 1));
    await Future.wait([first, second]);
    expect(store.saved.map((v) => v.concurrency), [5, 4]);
    expect(c.read(libraryUpdateConfigGlitchProvider).concurrency, 4);
    store.fail = true;
    await expectLater(
      n.update(const LibraryUpdateConfigGlitch(concurrency: 2)),
      throwsA(isA<FileSystemException>()),
    );
    expect(c.read(libraryUpdateConfigGlitchProvider).concurrency, 4);
    store.fail = false;
    await Future.wait([
      n.updateValues(concurrency: 3),
      n.updateValues(perSource: 1),
    ]);
    expect(c.read(libraryUpdateConfigGlitchProvider).perSource, 1);
    expect(c.read(libraryUpdateConfigGlitchProvider).concurrency, 3);
  });
  test('config store propagates a filesystem write failure', () async {
    final root = Directory.systemTemp.createTempSync('glitch-write');
    addTearDown(() => root.deleteSync(recursive: true));
    final blocker = File('${root.path}/file')..writeAsStringSync('x');
    final store = LibraryUpdateConfigStoreGlitch(
      () async => Directory(blocker.path),
    );
    await expectLater(
      store.save(LibraryUpdateConfigGlitch.defaults),
      throwsA(isA<FileSystemException>()),
    );
  });
  test('explicit visibility write repairs corruption and serializes subsequent writes', () async {
    final root = Directory.systemTemp.createTempSync('glitch-write');
    addTearDown(() => root.deleteSync(recursive: true));
    final file = File('${root.path}/glitch_detail_visibility.json')
      ..writeAsStringSync('{');
    final c = ProviderContainer(
      overrides: [
        availableMangaUpscaleModesProviderGlitch.overrideWith(
          (ref) => MangaUpscaleModeGlitch.local,
        ),
        hideDetailDiscoveryGlitchProvider.overrideWith(
          () => HideDetailDiscoveryGlitch(directory: () async => root),
        ),
      ],
      retry: (_, _) => null,
    );
    addTearDown(c.dispose);
    await expectLater(
      c.read(hideDetailDiscoveryGlitchProvider.future),
      throwsFormatException,
    );
    final n = c.read(hideDetailDiscoveryGlitchProvider.notifier);
    await Future.wait([n.setHidden(true), n.setHidden(false)]);
    expect(c.read(hideDetailDiscoveryGlitchProvider).value, false);
    expect(file.readAsStringSync(), contains('false'));
    c.invalidate(hideDetailDiscoveryGlitchProvider);
    expect(await c.read(hideDetailDiscoveryGlitchProvider.future), false);
  });
}
