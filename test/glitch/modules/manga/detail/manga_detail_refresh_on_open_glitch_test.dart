import 'dart:async';
import 'dart:io';

import 'package:bot_toast/bot_toast.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/eval/model/m_chapter.dart';
import 'package:mangayomi/eval/model/m_manga.dart';
import 'package:mangayomi/glitch/eval/mihon/detail_glitch.dart';
import 'package:mangayomi/glitch/services/library_update_concurrency_glitch.dart';
import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/l10n/l10n_delegates.dart';
import 'package:mangayomi/main.dart' as app;
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/modules/manga/detail/manga_detail_main.dart';
import 'package:mangayomi/modules/manga/detail/providers/update_manga_detail_providers.dart';
import 'package:mangayomi/providers/storage_provider.dart';
import 'package:mangayomi/repositories/db_write_queue.dart';
import 'package:mangayomi/services/get_detail.dart';
import 'package:material_ui/material_ui.dart';

import '../../../repositories/settle_database_glitch.dart';

class _Store extends LibraryUpdateConfigStoreGlitch {
  _Store(this.config) : super(() async => Directory.systemTemp);
  final LibraryUpdateConfigGlitch config;

  @override
  Future<LibraryUpdateConfigGlitch> load() async => config;
}

class _Harness {
  _Harness(this.tester, {required bool refreshOnOpen}) {
    container = ProviderContainer(
      overrides: [
        libraryUpdateConfigGlitchProvider.overrideWith(
          () => LibraryUpdateConfigNotifierGlitch(
            _Store(LibraryUpdateConfigGlitch(refreshOnOpen: refreshOnOpen)),
          ),
        ),
        getDetailProvider.overrideWith((ref, args) {
          requested.add(args.url);
          return (responses[args.url] ??= Completer<MManga>()).future;
        }),
      ],
    );
    addTearDown(container.dispose);
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  final WidgetTester tester;
  late final ProviderContainer container;
  final navigator = GlobalKey<NavigatorState>();
  final requested = <String>[];
  final responses = <String, Completer<MManga>>{};

  Future<void> start() => tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        navigatorKey: navigator,
        builder: BotToastInit(),
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const SizedBox(),
      ),
    ),
  );

  Future<void> open(int id) => push(MangaReaderDetail(mangaId: id));

  Future<void> push(Widget page) async {
    unawaited(
      navigator.currentState!.push(
        MaterialPageRoute<void>(builder: (_) => page),
      ),
    );
    await settle();
  }

  Future<void> pop() async {
    navigator.currentState!.pop();
    await settle();
  }

  // Advance animations on the test clock while still yielding to native Isar.
  Future<void> tick([int waitMs = 1]) async {
    await tester.runAsync(
      () => Future<void>.delayed(Duration(milliseconds: waitMs)),
    );
    await tester.pump(const Duration(milliseconds: 20));
  }

  Future<void> settle() async {
    for (var i = 0; i < 25; i++) {
      await tick();
    }
    var idle = false;
    unawaited(dbWriteQueue.run(() {}).then((_) => idle = true));
    for (var i = 0; i < 1000 && !idle; i++) {
      await tick(20);
    }
    expect(idle, isTrue);
    for (var i = 0; i < 5; i++) {
      await tick();
    }
  }

  Future<void> close() async {
    BotToast.cleanAll();
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 5));
    await settleDatabaseGlitch(tester);
    expect(tester.takeException(), isNull);
  }
}

void main() {
  late Directory dir;
  late Isar db;
  var next = 100;

  setUpAll(() async {
    await Isar.initializeIsarCore(download: true);
    dir = await Directory.systemTemp.createTemp('detail-refresh-on-open-');
    db = await StorageProvider().initDB(dir.path);
    app.isar = db;
    db.writeTxnSync(
      () => db.sources.putAllSync([
        for (final type in ItemType.values)
          Source(
            id: type.index + 1,
            name: 'Fixture',
            lang: 'en',
            isAdded: true,
            itemType: type,
          ),
      ]),
    );
  });

  tearDownAll(() async {
    await db.close(deleteFromDisk: true);
    if (await dir.exists()) await dir.delete(recursive: true);
  });

  Manga work({
    ItemType type = ItemType.manga,
    bool cached = true,
    bool local = false,
  }) {
    final id = next++;
    final manga = Manga(
      id: id,
      name: 'Series $id',
      sourceId: type.index + 1,
      source: 'Fixture',
      lang: 'en',
      link: '/work/$id',
      author: '',
      artist: '',
      genre: [],
      imageUrl: null,
      status: Status.ongoing,
      description: '',
      favorite: true,
      itemType: type,
      isLocalArchive: local,
      lastUpdate: cached ? 1 : 0,
    );
    db.writeTxnSync(() {
      db.mangas.putSync(manga);
      if (!cached) return;
      final chapter = Chapter(
        mangaId: id,
        name: 'Chapter 1',
        url: '/work/$id/1',
        isRead: true,
        lastPageRead: '7',
      )..manga.value = manga;
      db.chapters.putSync(chapter);
      chapter.manga.saveSync();
    });
    return manga;
  }

  MManga catalog(Manga manga, int count) => MManga(
    name: manga.name,
    link: manga.link,
    chapters: [
      for (var i = count; i > 0; i--)
        MChapter(name: 'Chapter $i', url: '${manga.link}/$i'),
    ],
  );

  List<Chapter> stored(Manga manga) =>
      db.chapters.filter().mangaIdEqualTo(manga.id).findAllSync();

  testWidgets(
    'a restricted first fetch shows sign-in status instead of a zero count',
    (tester) async {
      final h = _Harness(tester, refreshOnOpen: true);
      final fresh = work(cached: false);
      await h.start();
      await h.open(fresh.id!);
      final denied = MihonDetailGlitch(description: 'Public description');
      await denied.loadChapters(() async => throw UnsupportedError('HTTP 401'));
      h.responses.remove(fresh.link)!.complete(denied);
      await h.settle();
      expect(find.text('Sign in required'), findsWidgets);
      expect(find.textContaining('0 chapters'), findsNothing);
      expect(db.mangas.getSync(fresh.id!)!.description, 'Public description');
      tester.view.physicalSize = const Size(1600, 1200);
      await h.settle();
      expect(find.text('Sign in required'), findsWidgets);
      await h.close();
    },
  );

  testWidgets('off leaves a cached series alone', (tester) async {
    final h = _Harness(tester, refreshOnOpen: false);
    final manga = work();
    await h.start();
    await h.open(manga.id!);
    expect(h.requested, isEmpty);
    expect(find.textContaining('Chapter 1'), findsWidgets);
    await h.close();
  });

  for (final type in [ItemType.manga]) {
    testWidgets('on refreshes a cached ${type.name} once for each opening', (
      tester,
    ) async {
      final h = _Harness(tester, refreshOnOpen: true);
      final manga = work(type: type);
      final link = manga.link!;
      await h.start();
      await h.open(manga.id!);
      expect(h.requested, [link]);
      expect(find.text(manga.name!), findsWidgets);
      expect(find.textContaining('1'), findsWidgets);
      expect(stored(manga), hasLength(1));

      await h.pop();
      await h.open(manga.id!);
      expect(h.requested, [link]);

      h.responses.remove(link)!.complete(catalog(manga, 2));
      await h.settle();
      expect(stored(manga), hasLength(2));
      final first = stored(manga).firstWhere((c) => c.url == '$link/1');
      expect((first.isRead, first.lastPageRead), (true, '7'));

      await h.push(const Scaffold());
      await h.pop();
      tester.view.physicalSize = const Size(1000, 700);
      await h.settle();
      expect(h.requested, [link]);

      await h.pop();
      await h.open(manga.id!);
      expect(h.requested, [link, link]);
      h.responses.remove(link)!.complete(catalog(manga, 2));
      await h.settle();
      expect(stored(manga), hasLength(2));
      await h.close();
    });
  }

  testWidgets('the first fetch is not repeated and a local series is skipped', (
    tester,
  ) async {
    final h = _Harness(tester, refreshOnOpen: true);
    final fresh = work(cached: false);
    await h.start();
    await h.open(fresh.id!);
    h.responses.remove(fresh.link)!.complete(catalog(fresh, 1));
    await h.settle();
    expect(h.requested, [fresh.link]);
    expect(stored(fresh), hasLength(1));
    await h.pop();
    tester.view.physicalSize = const Size(1600, 1200);
    await h.open(work(local: true).id!);
    expect(h.requested, [fresh.link]);
    await h.close();
  });

  testWidgets('only automatic refresh with a catalog is silent', (
    tester,
  ) async {
    final h = _Harness(tester, refreshOnOpen: true);
    final manga = work();
    await h.start();
    await h.open(manga.id!);
    h.responses
        .remove(manga.link)!
        .completeError(const SocketException('offline'));
    await h.settle();
    expect(find.textContaining('offline'), findsNothing);
    expect(find.textContaining('Chapter 1'), findsWidgets);

    final manual = tester
        .widget<RefreshIndicator>(find.byType(RefreshIndicator))
        .onRefresh();
    await h.settle();
    h.responses
        .remove(manga.link)!
        .completeError(const SocketException('manual-offline'));
    await h.settle();
    await manual;
    expect(find.textContaining('manual-offline'), findsOneWidget);

    await h.pop();
    final fresh = work(cached: false);
    await h.open(fresh.id!);
    h.responses
        .remove(fresh.link)!
        .completeError(const SocketException('first-offline'));
    await h.settle();
    expect(find.textContaining('first-offline'), findsOneWidget);
    await h.close();
  });

  testWidgets('a failure keeps the list and the progress, and joins a refresh '
      'already running', (tester) async {
    final h = _Harness(tester, refreshOnOpen: true);
    final manga = work();
    final link = manga.link!;
    await h.start();
    await h.container.read(libraryUpdateConfigGlitchProvider.notifier).ready;
    Object? failure;
    final library = h.container
        .read(
          updateMangaDetailProvider(
            mangaId: manga.id,
            isInit: false,
            showToast: false,
          ).future,
        )
        .then<void>((_) {}, onError: (Object e) => failure = e);
    await h.settle();
    await h.open(manga.id!);
    expect(h.requested, [link]);
    h.responses.remove(link)!.completeError(const SocketException('offline'));
    await h.settle();
    await library;
    expect(failure, isA<SocketException>());
    final chapter = stored(manga).single;
    expect((chapter.isRead, chapter.lastPageRead), (true, '7'));
    expect(find.textContaining('Chapter 1'), findsWidgets);
    expect(find.byType(RefreshProgressIndicator), findsNothing);
    expect(find.textContaining('offline'), findsNothing);

    await h.pop();
    await h.open(manga.id!);
    expect(h.requested, [link, link]);
    h.responses.remove(link)!.complete(catalog(manga, 1));
    await h.settle();
    await h.close();
  });
}
