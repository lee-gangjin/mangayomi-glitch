import 'package:mangayomi/modules/browse/global_search/global_search_screen.dart';
import 'package:mangayomi/glitch/services/wireguard/exit_route_glitch.dart';
import 'package:mangayomi/glitch/services/wireguard/exit_store_glitch.dart';
import 'package:mangayomi/l10n/l10n_delegates.dart';
import 'package:mangayomi/eval/model/filter.dart';
import 'package:mangayomi/glitch/modules/manga/detail/widgets/author_link_glitch.dart';
import 'package:shiori/shiori.dart';

import 'dart:io';
import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:mangayomi/utils/cached_network.dart';

import 'package:material_ui/material_ui.dart';
import 'package:mangayomi/eval/model/m_pages.dart';
import 'package:mangayomi/eval/model/m_manga.dart';
import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/modules/manga/home/manga_home_screen.dart';
import 'package:mangayomi/services/get_popular.dart';
import 'package:mangayomi/services/get_latest_updates.dart';
import 'package:mangayomi/services/supports_latest.dart';
import 'package:mangayomi/services/search.dart';
import 'package:mangayomi/glitch/services/isolate_service_glitch.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/eval/model/source_preference.dart';
import 'package:mangayomi/main.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/download.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/modules/reader_common/mixins/chapter_controller_mixin.dart';
import 'package:mangayomi/utils/chapter_recognition.dart';
import 'package:mangayomi/utils/extensions/manga_extensions.dart';
import 'package:mangayomi/utils/headers.dart';

class Navigation with ChapterControllerMixin {
  @override
  final Chapter chapter;
  Navigation(this.chapter);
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
    directory = Directory.systemTemp.createTempSync(
      'glitch_metadata_navigation',
    );
    isar = await Isar.open(
      [
        MangaSchema,
        ChapterSchema,
        SettingsSchema,
        SourceSchema,
        DownloadSchema,
        SourcePreferenceSchema,
        SourcePreferenceStringValueSchema,
      ],
      directory: directory.path,
      name: 'glitch_${directory.path.hashCode}',
    );
    isar.writeTxnSync(
      () => isar.settings.putSync(
        Settings()
          ..chapterFilterUnreadList = []
          ..chapterFilterBookmarkedList = []
          ..chapterFilterDownloadedList = [],
      ),
    );
  });
  tearDown(() async {
    await TestWidgetsFlutterBinding.instance.runAsync(() async {
      await isar.close(deleteFromDisk: true);
      directory.deleteSync(recursive: true);
    });
  });

  test('primed headers preserve precedence and invalidate for settings, code and base URL', () async {
    final source =
        Source(
            id: 41,
            name: 'test',
            lang: 'en',
            isAdded: true,
            baseUrl: 'https://example.com',
            headers: '{"X-Base":"kept","Referer":"base"}',
          )
          ..sourceCodeLanguage = SourceCodeLanguage.javascript
          ..sourceCode = '''class DefaultExtension extends MProvider {
        getHeaders(url) { return {Referer: url, Token: new SharedPreferences().get('token'), StringValue: new SharedPreferences().getString('value', '')}; }
      }''';
    final preference = SourcePreference(
      id: 1,
      sourceId: 41,
      key: 'token',
      editTextPreference: EditTextPreference(value: 'one'),
    );
    final string = SourcePreferenceStringValue(
      id: 1,
      sourceId: 41,
      key: 'value',
      value: 'first',
    );
    isar.writeTxnSync(() {
      isar.sources.putSync(source);
      isar.sourcePreferences.putSync(preference);
      isar.sourcePreferenceStringValues.putSync(string);
    });
    sourceExitFileGlitch.file = () async => File('${directory.path}/exit.json');
    await sourceExitFileGlitch.reload();
    final key = headersKeyGlitch(source);
    primeHeadersGlitch(key, source, {
      'Referer': 'prepared',
      'Token': 'one',
      'StringValue': 'first',
    });
    final container = ProviderContainer();
    final provider = headersProvider(source: 'test', lang: 'en', sourceId: 41);
    final sub = container.listen(provider, (_, _) {});
    try {
      expect(container.read(provider), {
        'X-Base': 'kept',
        'Referer': 'prepared',
        'Token': 'one',
        'StringValue': 'first',
      });
      isar.writeTxnSync(
        () => isar.sourcePreferences.putSync(
          preference..editTextPreference!.value = 'two',
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await container.pump();
      expect(headersKeyGlitch(source), isNot(key));
      expect(container.read(provider)['Token'], 'two');
      isar.writeTxnSync(
        () =>
            isar.sourcePreferenceStringValues.putSync(string..value = 'second'),
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await container.pump();
      expect(container.read(provider)['StringValue'], 'second');
      isar.writeTxnSync(
        () => isar.sources.putSync(source..baseUrl = 'https://changed.example'),
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await container.pump();
      expect(container.read(provider)['Referer'], 'https://changed.example');
      isar.writeTxnSync(
        () => isar.sources.putSync(
          source..sourceCode = 'class DefaultExtension extends MProvider { getHeaders() { return {Referer:"new-code"}; } }',
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await container.pump();
      expect(container.read(provider)['Referer'], 'new-code');
      final direct = headersKeyGlitch(source);
      final gone = headersProvider(source: 'gone', lang: 'en', sourceId: 99);
      expect(container.read(provider).keys, isNot(contains(exitHeaderGlitch)));
      expect(container.read(gone), isEmpty);
      final exits = container.read(sourceExitGlitchProvider.notifier);
      await exits.set(41, 'node:a');
      await exits.set(99, 'assistant');
      await container.pump();
      expect(headersKeyGlitch(source), isNot(direct));
      expect(ExitRouteGlitch.of(container.read(provider)), 'node:a');
      expect(container.read(provider)['Referer'], 'new-code');
      expect(ExitRouteGlitch.of(container.read(gone)), 'assistant');
      await exits.set(41, null);
      await container.pump();
      expect(headersKeyGlitch(source), direct);
      expect(container.read(provider).keys, isNot(contains(exitHeaderGlitch)));
      await exits.set(99, null);
    } finally {
      sub.close();
      container.dispose();
    }
  });

  test('navigation preserves filtering, decimals, seasons, raw fallback and boundaries', () {
    final manga = Manga(
      source: 'test',
      author: '',
      artist: '',
      genre: [],
      imageUrl: '',
      lang: 'en',
      link: '/',
      name: 'Example',
      status: Status.ongoing,
      description: '',
      sourceId: 1,
    )..id = 1;
    isar.writeTxnSync(() => isar.mangas.putSync(manga));
    final names = [
      'Season 1 Chapter 1',
      'Season 1 Chapter 2',
      'Season 1 Chapter 2',
      'Season 1 Chapter 2.5',
      'Season 1 Chapter 3',
      'Special',
      'Prologue',
      'Season 2 Chapter 1',
      'Season 2 Chapter 2',
    ];
    final chapters = [
      for (var i = 0; i < names.length; i++)
        Chapter(
          id: i + 1,
          mangaId: 1,
          name: names[i],
          scanlator: i == 2 ? 'duplicate' : 'main',
        )..manga.value = manga,
    ];
    manga.chapters.addAll(chapters);
    void verify() {
      final raw = manga.chapters.toList();
      for (final chapter in chapters) {
        final filtered = manga.getChapterListForReading(current: chapter);
        final nav = Navigation(chapter);
        final present = filtered.any((c) => c.id == chapter.id);
        final list = present ? filtered : raw;
        final index = list.indexWhere((c) => c.id == chapter.id);
        expect(nav.getChapterIndex(), (index, present));
        expect(nav.hasNextChapter, index < list.length - 1);
        expect(nav.hasPreviousChapter, index > 0);
        if (index > 0) {
          expect(nav.getPrevChapter().id, list[index - 1].id);
        } else {
          expect(nav.getPrevChapter, throwsRangeError);
        }
        if (index < list.length - 1) {
          expect(nav.getNextChapter().id, list[index + 1].id);
        } else {
          expect(nav.getNextChapter, throwsRangeError);
        }
      }
    }

    verify();
    expect(
      manga.getChapterListForReading().map((c) => c.id),
      containsAll([4, 6, 7, 8, 9]),
    );
    final settings = isar.settings.getSync(227)!;
    for (final unread in [0, 1, 2]) {
      for (final bookmarked in [0, 1, 2]) {
        for (final downloaded in [0, 1, 2]) {
          settings
            ..chapterFilterUnreadList = [
              ChapterFilterUnread(mangaId: 1, type: unread),
            ]
            ..chapterFilterBookmarkedList = [
              ChapterFilterBookmarked(mangaId: 1, type: bookmarked),
            ]
            ..chapterFilterDownloadedList = [
              ChapterFilterDownloaded(mangaId: 1, type: downloaded),
            ]
            ..filterScanlatorList = [
              FilterScanlator(mangaId: 1, scanlators: ['duplicate']),
            ];
          isar.writeTxnSync(() => isar.settings.putSync(settings));
          chapters[1].isRead = !chapters[1].isRead!;
          chapters[3].isBookmarked = !chapters[3].isBookmarked!;
          isar.writeTxnSync(
            () => isar.downloads.putSync(
              Download(
                id: 4,
                succeeded: 1,
                failed: 0,
                total: 1,
                isDownload: downloaded == 1,
                isStartDownload: false,
              ),
            ),
          );
          verify();
        }
      }
    }
    settings
      ..chapterFilterUnreadList = []
      ..chapterFilterBookmarkedList = []
      ..chapterFilterDownloadedList = [];
    isar.writeTxnSync(() => isar.settings.putSync(settings));
    chapters[3].name = 'Season 1 Chapter 20.5';
    verify();
    expect(Navigation(chapters[3]).hasNextChapter, true);
    final legacy = ChapterRecognition();
    for (final title in ['Example', 'Other Title']) {
      for (final chapter in chapters) {
        expect(
          ChapterRecognition.remembered(title, chapter.name!),
          legacy.rawSeasonAndNumber(title, chapter.name!),
        );
      }
    }
  });

  testWidgets('replacing a search releases queued and running rows', (
    tester,
  ) async {
    final first = Completer<MPages>();
    final second = Completer<MPages>();
    final queries = <String>[];
    isar.writeTxnSync(() {
      for (var i = 1; i <= 5; i++) {
        isar.sources.putSync(
          Source(id: i, name: 'Source $i', lang: 'en', isAdded: true),
        );
      }
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          getPopularProvider.overrideWith(
            (ref, args) => fail('Unrequested Popular'),
          ),
          searchProvider.overrideWith((ref, args) {
            queries.add(args.query);
            return args.query == 'first' ? first.future : second.future;
          }),
        ],
        child: MaterialApp(
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const GlobalSearchScreen(
            search: 'first',
            itemType: ItemType.manga,
          ),
        ),
      ),
    );
    await tester.pump();
    expect(queries, List.filled(3, 'first'));
    Future<void> search(String text) async {
      await tester.enterText(find.byType(TextField), text);
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pump();
      await tester.pump();
    }

    await search('second');
    first.complete(MPages(list: []));
    await tester.pump();
    expect(queries, [...List.filled(3, 'first'), ...List.filled(3, 'second')]);
    second.complete(MPages(list: []));
    await tester.pumpAndSettle();
    expect(find.byType(ExpansionTile), findsOneWidget);
    await search('third');
    expect(find.byType(ExpansionTile), findsNothing);
    await tester.pumpAndSettle();
    expect(queries, [
      ...List.filled(3, 'first'),
      ...List.filled(5, 'second'),
      ...List.filled(5, 'third'),
    ]);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('author tap searches only the same source with its author filter', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final source =
          Source(id: 98, name: 'Author source', lang: 'en', isAdded: true)
            ..sourceCodeLanguage = SourceCodeLanguage.aidoku
            ..filterList =
                '{"filters":[{"type_name":"TextFilter","type":"author","name":"Author","state":""}]}';
      isar.writeTxnSync(() => isar.sources.putSync(source));
      final manga = Manga.fromJson({
        'favorite': false,
        'status': 0,
        'author': 'Jane Doe',
        'sourceId': 98,
        'source': source.name,
        'lang': 'en',
      });
      var searches = 0;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            getPopularProvider.overrideWith(
              (ref, args) => throw StateError('must search'),
            ),
            searchProvider.overrideWith((ref, args) async {
              searches++;
              expect(args.source.id, 98);
              expect(args.query, '');
              expect((args.filterList.single as TextFilter).state, 'Jane Doe');
              return MPages(list: [], hasNextPage: false);
            }),
          ],
          child: MaterialApp(
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: AuthorLinkGlitch(manga: manga, sourceExist: true),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Jane Doe'));
      await tester.pumpAndSettle();
      expect(find.byType(MangaHomeScreen), findsOneWidget);
      expect(searches, greaterThan(0));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });
  });

  for (final latest in [false, true]) {
    testWidgets(
      'latest entry follows capability $latest through retry and refresh',
      (tester) async {
        await tester.runAsync(() async {
          final source = Source(id: 99, name: 'Fixture', lang: 'en')
            ..sourceCodeLanguage = SourceCodeLanguage.aidoku
            ..supportLatest = !latest;
          final calls = <String>[];
          Future<MPages> list(String tab) async {
            calls.add(tab);
            if (calls.length == 1) throw const SocketException('offline');
            return MPages(list: [], hasNextPage: false);
          }

          await tester.pumpWidget(
            ProviderScope(
              retry: (_, _) => null,
              overrides: [
                supportsLatestProvider.overrideWith((ref, args) => latest),
                getLatestUpdatesProvider.overrideWith(
                  (ref, args) => list('latest'),
                ),
                getPopularProvider.overrideWith((ref, args) => list('popular')),
              ],
              child: MaterialApp(
                localizationsDelegates: appLocalizationsDelegates,
                supportedLocales: AppLocalizations.supportedLocales,
                home: MangaHomeScreen(source: source, isLatest: true),
              ),
            ),
          );
          await tester.pumpAndSettle();
          final tab = latest ? 'latest' : 'popular';
          expect(calls, [tab]);
          expect(find.text('Latest'), latest ? findsOneWidget : findsNothing);
          await tester.tap(find.text('Retry'));
          await tester.pumpAndSettle();
          expect(calls, [tab, tab]);
          final refreshed = tester
              .widget<RefreshIndicator>(find.byType(RefreshIndicator))
              .onRefresh();
          await tester.pump();
          await refreshed;
          await tester.pumpAndSettle();
          expect(calls, [tab, tab, tab]);
          await tester.pumpWidget(const SizedBox.shrink());
        });
      },
    );
  }

  testWidgets(
    'browse keeps Aidoku metadata and discards pagination from the previous query',
    (tester) async {
      await tester.runAsync(() async {
        final picture = ui.PictureRecorder();
        Canvas(picture).drawRect(const Rect.fromLTWH(0, 0, 1, 1), Paint());
        final recording = picture.endRecording();
        final image = await recording.toImage(1, 1);
        recording.dispose();
        final cover = coverProvider('https://example.com/cover');
        final key = await cover.obtainKey(const ImageConfiguration());
        PaintingBinding.instance.imageCache.putIfAbsent(
          key,
          () => OneFrameImageStreamCompleter(
            SynchronousFuture(ImageInfo(image: image)),
          ),
        );
        final settings = isar.settings.getSync(227)!
          ..mangaHomeDisplayType = DisplayType.list;
        isar.writeTxnSync(() => isar.settings.putSync(settings));
        final source = Source(id: 99, name: 'Aidoku', lang: 'en')
          ..sourceCodeLanguage = SourceCodeLanguage.aidoku
          ..filterList =
              '{"filters":[{"type_name":"TextFilter","name":"Query","state":"default"}]}';
        final more = Completer<MPages>();
        var emptyLastPage = true;
        GlitchRequestCancellation? previous;
        MPages pages(String name, bool hasNext) => MPages(
          list: [
            MManga(
              name: name,
              link: '/$name',
              imageUrl: 'https://example.com/cover',
            ),
          ],
          hasNextPage: hasNext,
        );
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              supportsLatestProvider.overrideWith((ref, args) => false),
              getLatestUpdatesProvider.overrideWith(
                (ref, args) => fail('No latest support'),
              ),
              getPopularProvider.overrideWith((ref, args) {
                previous = args.cancellation;
                return args.page == 1
                    ? Future.value(pages('First result', true))
                    : more.future;
              }),
              searchProvider.overrideWith(
                (ref, args) async => args.page == 1
                    ? pages('New result', true)
                    : emptyLastPage
                    ? MPages(list: [])
                    : pages('Final result', false),
              ),
            ],
            child: MaterialApp(
              localizationsDelegates: appLocalizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: MangaHomeScreen(source: source, isLatest: true),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Filter'), findsOneWidget);
        expect(find.text('First result'), findsOneWidget);
        await tester.tap(find.text('Load more'));
        await tester.pump();
        await tester.tap(find.byIcon(Symbols.search_rounded));
        await tester.pump();
        await tester.enterText(find.byType(TextField), 'new');
        await tester.testTextInput.receiveAction(TextInputAction.search);
        await tester.pumpAndSettle();
        expect(
          previous!.throwIfCancelled,
          throwsA(isA<GlitchRequestCancelled>()),
        );
        expect(find.text('New result'), findsOneWidget);
        more.complete(pages('Obsolete result', false));
        await tester.pumpAndSettle();
        expect(find.text('Obsolete result'), findsNothing);
        expect(find.text('New result'), findsOneWidget);
        await tester.tap(find.text('Load more'));
        await tester.pumpAndSettle();
        expect(find.text('Load more'), findsNothing);
        expect(find.text('New result'), findsOneWidget);
        emptyLastPage = false;
        final refresh = tester
            .widget<RefreshIndicator>(find.byType(RefreshIndicator))
            .onRefresh();
        await tester.pump();
        await refresh;
        await tester.pumpAndSettle();
        await tester.tap(find.text('Load more'));
        await tester.pumpAndSettle();
        expect(find.text('Final result'), findsOneWidget);
        expect(find.text('Load more'), findsNothing);
        expect(tester.takeException(), isNull);
        await Future<void>.delayed(const Duration(milliseconds: 50));
        await tester.pump();
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      });
    },
  );
}
