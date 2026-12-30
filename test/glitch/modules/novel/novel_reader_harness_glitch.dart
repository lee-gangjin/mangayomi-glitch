import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/glitch/services/novel_defaults_glitch.dart';
import 'package:mangayomi/main.dart' as app;
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/providers/storage_provider.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

class _Paths extends PathProviderPlatform {
  _Paths(this.path);
  final String path;
  @override
  Future<String?> getApplicationSupportPath() async => path;
}

late Directory directory;
late Isar db;
late Chapter chapter;
late List<Chapter> chapters;
final calls = <String>[];
final spoken = <String>[];

void novelReaderHarnessGlitch({int count = 6, bool tts = false}) {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final previous = HttpOverrides.current;
    HttpOverrides.global = null;
    try {
      await Isar.initializeIsarCore(download: true);
    } finally {
      HttpOverrides.global = previous;
    }
  });
  setUp(() async {
    calls.clear();
    spoken.clear();
    directory = Directory.systemTemp.createTempSync('novel-tts-');
    db = await StorageProvider().initDB(directory.path);
    app.isar = db;
    final manga = Manga(
      source: 'source',
      author: '',
      artist: '',
      genre: [],
      imageUrl: '',
      lang: 'ko',
      link: '/novel',
      name: 'Novel',
      status: Status.ongoing,
      description: '',
      sourceId: 1,
      itemType: ItemType.novel,
    );
    db.writeTxnSync(() {
      db.mangas.putSync(manga);
      chapter = Chapter(
        mangaId: manga.id,
        name: 'Chapter',
        url: '/novel/1',
        lastPageRead: '0',
      )..manga.value = manga;
      db.chapters.putSync(chapter);
      chapter.manga.saveSync();
      chapters = [chapter];
      if (count > 1) {
        chapter.name = "Chapter 1";
        db.chapters.putSync(chapter);
        for (var i = 2; i <= count; i++) {
          final next = Chapter(
            mangaId: manga.id,
            name: "Chapter $i",
            url: "/novel/$i",
            lastPageRead: "0",
          )..manga.value = manga;
          db.chapters.putSync(next);
          next.manga.saveSync();
          chapters.add(next);
        }
        manga.chapters.addAll(chapters);
        manga.chapters.saveSync();
      }

      db.settings.putSync(
        Settings(fullScreenReader: true, keepScreenOnReader: false)
          ..personalReaderModeList = [
            PersonalReaderMode()
              ..mangaId = manga.id
              ..readerMode = ReaderMode.ltr,
          ]
          ..sortChapterList = []
          ..chapterFilterDownloadedList = []
          ..chapterFilterUnreadList = []
          ..chapterFilterBookmarkedList = []
          ..filterScanlatorList = [],
      );
    });
    final previousPaths = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _Paths(directory.path);
    addTearDown(() => PathProviderPlatform.instance = previousPaths);
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    for (final name in ['window_manager', 'flutter_tts']) {
      messenger.setMockMethodCallHandler(MethodChannel(name), (call) async {
        if (call.method == 'getLanguages') return <String>[];
        if (call.method == 'speak') {
          final text = call.arguments;
          spoken.add(text is Map ? text['text'] as String : text as String);
        }
        return tts && name == 'flutter_tts' ? 1 : false;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(MethodChannel(name), null),
      );
    }
    messenger.setMockMessageHandler(
      'dev.flutter.pigeon.wakelock_plus_platform_interface.WakelockPlusApi.toggle',
      (_) async => const StandardMessageCodec().encodeMessage([null]),
    );
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method.startsWith('SystemChrome.setEnabledSystemUI')) {
        calls.add(call.method);
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
  });
  tearDown(() async {
    NovelDefaultsGlitch.current = NovelDefaultsConfigGlitch.defaults;
    await db.close(deleteFromDisk: true);
    directory.deleteSync(recursive: true);
  });
}

Future<void> pumpNovelUntilGlitch(
  WidgetTester tester,
  bool Function() ready,
) async {
  const tick = Duration(milliseconds: 5);
  final clock = Stopwatch()..start();
  while (!ready() && clock.elapsed < const Duration(seconds: 10)) {
    await tester.runAsync(() => Future<void>.delayed(tick));
    await tester.pump(tick);
  }
}
