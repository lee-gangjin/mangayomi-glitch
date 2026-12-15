import 'package:mangayomi/l10n/l10n_delegates.dart';

import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/glitch/services/live_sync/account_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/remote_progress_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/runtime_glitch.dart';
import 'package:mangayomi/main.dart' as app;
import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/modules/novel/novel_reader_view.dart';
import 'package:mangayomi/providers/storage_provider.dart';
import 'package:mangayomi/repositories/db_write_queue.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

class _Paths extends PathProviderPlatform {
  _Paths(this.path);
  final String path;
  @override
  Future<String?> getApplicationSupportPath() async => path;
}

class _SignedIn extends LiveSyncAccountGlitch {
  @override
  LiveSyncStateGlitch build() => LiveSyncStateGlitch(
    session: LiveSyncSessionGlitch('https://sync.example', {
      for (final key in [
        'account_id',
        'device_id',
        'email',
        'access_token',
        'refresh_token',
        'access_expires',
        'refresh_expires',
      ])
        key: '2099-01-01T00:00:00Z',
    }),
  );
}

class _Ahead extends LiveSyncRuntimeGlitch {
  @override
  LiveSyncStatusGlitch build() => const LiveSyncStatusGlitch();
  @override
  Future<RemoteChapterProgressGlitch?> chapterProgressGlitch(int id) async =>
      const RemoteChapterProgressGlitch(read: false, position: .8);
}

void main() {
  late Directory directory;
  late Isar db;
  late Chapter chapter;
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
    directory = Directory.systemTemp.createTempSync('novel-reader-lifecycle-');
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
        lastPageRead: '0.25',
      )..manga.value = manga;
      db.chapters.putSync(chapter);
      chapter.manga.saveSync();
      db.settings.putSync(
        Settings(fullScreenReader: false, keepScreenOnReader: false)
          ..personalReaderModeList = [
            PersonalReaderMode()
              ..mangaId = manga.id
              ..readerMode = ReaderMode.verticalContinuous,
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
      messenger.setMockMethodCallHandler(
        MethodChannel(name),
        (_) async => false,
      );
      addTearDown(
        () => messenger.setMockMethodCallHandler(MethodChannel(name), null),
      );
    }
    messenger.setMockMessageHandler(
      'dev.flutter.pigeon.wakelock_plus_platform_interface.WakelockPlusApi.toggle',
      (_) async => const StandardMessageCodec().encodeMessage([null]),
    );
  });
  tearDown(() async {
    await db.close(deleteFromDisk: true);
    directory.deleteSync(recursive: true);
  });

  testWidgets('coming back moves on to where another device got to', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final html = List.generate(
      600,
      (i) => '<p>Paragraph $i: enough text to make this chapter scroll.</p>',
    ).join();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          liveSyncAccountProviderGlitch.overrideWith(_SignedIn.new),
          liveSyncRuntimeProviderGlitch.overrideWith(_Ahead.new),
        ],
        child: MaterialApp(
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: NovelWebView(chapter: chapter, result: AsyncData((html, null))),
        ),
      ),
    );
    final dynamic state = tester.state(find.byType(NovelWebView));
    Future<void> settle() async {
      for (var i = 0; i < 20; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    for (var i = 0; !state.scrolled && i < 10; i++) {
      await settle();
    }
    expect(state.offset, closeTo(.25, .02));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await settle();
    expect(state.offset, closeTo(.8, .02));
    // Leaving saves once more; the queue is emptied so the next test does not wait behind this one.
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 3));
    var saved = false;
    dbWriteQueue
        .run(() {})
        .then((_) => dbWriteQueue.run(() {}))
        .then((_) => saved = true);
    for (var i = 0; i < 100 && !saved; i++) {
      await settle();
    }
    await settle();
    expect(
      double.parse(db.chapters.getSync(chapter.id!)!.lastPageRead!),
      closeTo(.8, .02),
    );
  });
}
