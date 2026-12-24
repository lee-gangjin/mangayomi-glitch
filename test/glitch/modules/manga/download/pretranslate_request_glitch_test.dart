import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:bot_toast/bot_toast.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/glitch/modules/manga/download/pretranslate_request_glitch.dart';
import 'package:mangayomi/glitch/providers/novel_translation_queue_glitch.dart';
import 'package:mangayomi/glitch/repositories/download_status_glitch.dart';
import 'package:mangayomi/glitch/repositories/novel_translation_store_glitch.dart';
import 'package:flutter/services.dart';
import 'package:mangayomi/glitch/services/translate/ai_api_glitch.dart';
import 'package:mangayomi/glitch/services/translate/assistant_client_glitch.dart';
import 'package:mangayomi/glitch/services/translate/download_translate_glitch.dart';
import 'package:mangayomi/glitch/services/translate/page_translate_glitch.dart';
import 'package:mangayomi/glitch/services/upscale/remote_upscale_glitch.dart';

import '../../../services/upscale/fake_assistant_token_glitch.dart';

import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/l10n/l10n_delegates.dart';
import 'package:mangayomi/main.dart' as app;
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/download.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/modules/manga/download/download_page_widget.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/providers/storage_provider.dart';
import 'package:mangayomi/repositories/db_write_queue.dart';
import 'package:mangayomi/services/downloaded_chapter.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shiori/shiori.dart';

import '../../../services/translate/title_translate_fake_glitch.dart';

class _Paths extends PathProviderPlatform {
  _Paths(this.path);
  final String path;
  @override
  Future<String?> getApplicationSupportPath() async => path;
}

class _NoTranslations extends NovelTranslationQueueGlitch {
  @override
  Future<List<NovelTranslationJobGlitch>> build() async => [];
}

const _nova = PageTranslateSettingGlitch(
  enabled: true,
  source: 'ja',
  target: 'en',
  ocr: 'assistant:nova',
);

class _Nova extends PageTranslateNotifierGlitch {
  @override
  Future<PageTranslateSettingGlitch> build() async => _nova;
}

class _Local extends PageTranslateNotifierGlitch {
  _Local(this.translator);
  final String translator;
  PageTranslateSettingGlitch get value => PageTranslateSettingGlitch(
    enabled: true,
    source: 'ja',
    target: 'en',
    translator: translator,
  );
  @override
  Future<PageTranslateSettingGlitch> build() async => value;
}

class _English extends L10nLocaleState {
  @override
  Locale build() => const Locale('en');
}

Manga _manga(ItemType itemType) => Manga(
  id: 7,
  artist: null,
  author: null,
  genre: null,
  imageUrl: null,
  lang: 'ja',
  link: null,
  name: 'Work',
  status: Status.unknown,
  description: null,
  sourceId: null,
  source: 'Src',
  itemType: itemType,
);

void main() {
  fakeAssistantTokenGlitch();
  late Directory directory;
  late HttpOverrides? previousHttp;
  setUp(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    previousHttp = HttpOverrides.current;
    HttpOverrides.global = null;
    assistantClientResetGlitch();
    await Isar.initializeIsarCore(download: true);
    directory = Directory.systemTemp.createTempSync('assistant_translate_');
    PathProviderPlatform.instance = _Paths(directory.path);
    RemoteUpscaleConfigStoreGlitch.reset();
    RemoteUpscaleConfigStoreGlitch.fileProvider = () async =>
        File('${directory.path}/assistant.json');
    app.isar = await StorageProvider().initDB(directory.path);
    app.isar.writeTxnSync(() => app.isar.settings.putSync(Settings()));
  });
  tearDown(() async {
    assistantClientResetGlitch();
    RemoteUpscaleConfigStoreGlitch.reset();
    await dbWriteQueue.run(() {});
    if (app.isar.isOpen) await app.isar.close(deleteFromDisk: true);
    directory.deleteSync(recursive: true);
    HttpOverrides.global = previousHttp;
  });

  Future<void> until(WidgetTester tester, bool Function() done) async {
    for (var i = 0; i < 500 && !done(); i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
    expect(done(), isTrue);
  }

  testWidgets(
    'a downloaded manga chapter lists translate ahead between send and '
    'delete, and says when the title does not translate ahead',
    (tester) async {
      final chapter = Chapter(id: 3, mangaId: 7, name: 'Ch 1')
        ..manga.value = _manga(ItemType.manga);
      app.isar.writeTxnSync(
        () => app.isar.downloads.putSync(
          Download(
            id: 3,
            succeeded: 2,
            failed: 0,
            total: 2,
            isDownload: true,
            isStartDownload: false,
          ),
        ),
      );
      final subscription = await tester.runAsync(() async {
        final ready = Completer<void>();
        final subscription = watchDownloadByChapterIdGlitch(3).listen((_) {
          if (!ready.isCompleted) ready.complete();
        });
        await ready.future;
        return subscription;
      });
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            novelTranslationQueueProviderGlitch.overrideWith(
              _NoTranslations.new,
            ),
          ],
          child: MaterialApp(
            builder: BotToastInit(),
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(body: ChapterPageDownload(chapter: chapter)),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byType(IconButton));
      await tester.pumpAndSettle();
      expect(
        tester
            .widgetList<ShioriMenuEntry>(find.byType(ShioriMenuEntry))
            .map((entry) => entry.item.label)
            .toList(),
        ['Send', 'Translate ahead', 'Delete'],
      );
      final menuContext = tester.element(find.byType(ChapterPageDownload));
      final novel = Chapter(id: 4, mangaId: 7, name: 'Ch 2')
        ..manga.value = _manga(ItemType.novel);
      expect(pretranslateMenuItemsGlitch(menuContext, novel), isEmpty);

      await tester.tap(find.text('Translate ahead'));
      await until(
        tester,
        () => find
            .textContaining('Overlay translation is off')
            .evaluate()
            .isNotEmpty,
      );
      expect(downloadTranslateOwnersGlitch, isEmpty);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(() => subscription!.cancel());
      await tester.pump();
    },
  );

  testWidgets(
    'the request sends every downloaded page with the reader keys once, '
    'marks the chapter, and reports a failed assistant',
    (tester) async {
      final bodies = <Map<String, dynamic>>[];
      late final Completer<void> secondPage;
      final server = await tester.runAsync(() async {
        secondPage = Completer<void>();
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        server.listen((request) async {
          if (request.uri.path == '/v1/health') {
            request.response.statusCode = 404;
            await request.response.close();
            return;
          }
          final body = jsonDecode(await utf8.decoder.bind(request).join());
          if (request.uri.path == '/v1/translate/manga') {
            request.response.write(
              jsonEncode({
                'texts': ['translated'],
              }),
            );
            await request.response.close();
            return;
          }
          bodies.add(body as Map<String, dynamic>);
          if (body['page'] == 1) await secondPage.future;
          request.response.write(
            jsonEncode({
              'blocks': [
                {
                  'rect': [.1, .1, .2, .5],
                  'text': 'source',
                  'translation': 'translated',
                },
              ],
              'page_hash': 'h' * 64,
            }),
          );
          await request.response.close();
        });
        return server;
      });
      File('${directory.path}/assistant.json').writeAsStringSync(
        jsonEncode({'url': 'http://127.0.0.1:${server!.port}'}),
      );
      final downloaded = Directory('${directory.path}/downloaded')
        ..createSync();
      final pages = [
        for (var i = 1; i <= 2; i++)
          File('${downloaded.path}/00$i.jpg')..writeAsBytesSync([i]),
      ];
      final chapter = Chapter(id: 3, mangaId: 7, name: 'Ch 1')
        ..manga.value = _manga(ItemType.manga);
      late BuildContext context;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            pageTranslateProviderGlitch.overrideWith(_Nova.new),
            pageTranslateOverrideProviderGlitch(7)
                .overrideWith(() => TitleTranslateFakeGlitch(7, _nova)),
            l10nLocaleStateProvider.overrideWith(_English.new),
          ],
          child: MaterialApp(
            builder: BotToastInit(),
            home: Builder(
              builder: (c) {
                context = c;
                return const SizedBox();
              },
            ),
          ),
        ),
      );
      Future<void> request() => pretranslateChapterGlitch(
        context,
        chapter,
        find: (_) async =>
            DownloadedChapter.fromPages(downloaded, pageFiles: pages),
      );
      var cancelled = false;
      downloadTranslateJobsGlitch[3] = (
        cancel: () => cancelled = true,
        retry: null,
      );
      await tester.runAsync(request);
      expect(bodies, isEmpty);
      cancelDownloadTranslateGlitch(3);
      expect(cancelled, isTrue);
      late Future<void> pending;
      await tester.runAsync(() async {
        pending = Future.wait([request(), request()]);
      });
      await until(
        tester,
        () => downloadTranslateStatesGlitch.value[3]?.done == 1,
      );
      expect(downloadTranslateStatesGlitch.value[3], (
        state: DownloadTranslateStateGlitch.running,
        done: 1,
        total: 2,
        error: null,
      ));
      expect(find.textContaining('ahead'), findsNothing, reason: 'no toast');
      secondPage.complete();
      await tester.runAsync(() => pending);
      await tester.pump();
      expect(downloadTranslateStatesGlitch.value[3], isNull);
      expect(find.textContaining('ahead'), findsNothing, reason: 'no toast');
      expect(bodies, hasLength(2));
      for (final body in bodies) {
        expect(body['series'], 'Src/Work');
        expect(body['chapter'], 'Ch 1');
        expect(body['target'], isNull);
      }
      expect([for (final body in bodies) body['page']], [0, 1]);
      final marker = await tester.runAsync(
        () async => downloadTranslationMarkerGlitch(
          3,
          source: 'ja',
          target: 'en',
          ocr: 'assistant:nova',
          assistant: await downloadTranslationContextGlitch(
            const PageTranslateSettingGlitch(ocr: 'assistant:nova'),
          ),
        ),
      );
      expect(marker!.existsSync(), isTrue);

      await tester.runAsync(request);
      expect(bodies, hasLength(2), reason: 'cached pages are not sent again');

      await tester.runAsync(() => server.close(force: true));
      pages.first.writeAsBytesSync([9]);
      await tester.runAsync(request);
      await tester.pump();
      await until(
        tester,
        () =>
            downloadTranslateStatesGlitch.value[3]?.state ==
            DownloadTranslateStateGlitch.failed,
      );
      expect(downloadTranslateOwnersGlitch, isEmpty);
      expect(downloadTranslateStatesGlitch.value[3]?.error, isNotEmpty);
      expect(find.textContaining('ahead'), findsNothing, reason: 'no toast');
      downloadTranslateStatesGlitch.value = const {};
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    },
  );

  testWidgets(
    'iPhone holds the marker check in the background, runs it once after '
    'returning, and a cancelled or interrupted check neither repeats pages '
    'nor loses the marker',
    (tester) async {
      var pagesSent = 0;
      final server = await tester.runAsync(() async {
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        server.listen((request) async {
          await utf8.decoder.bind(request).join();
          if (request.uri.path == '/v1/health') {
            request.response.statusCode = 404;
          } else if (request.uri.path == '/v1/translate/manga') {
            request.response.write(
              jsonEncode({
                'texts': ['translated'],
              }),
            );
          } else {
            pagesSent++;
            request.response.write(
              jsonEncode({
                'blocks': [
                  {
                    'rect': [.1, .1, .2, .5],
                    'text': 'source',
                    'translation': 'translated',
                  },
                ],
                'page_hash': 'h' * 64,
              }),
            );
          }
          await request.response.close();
        });
        return server;
      });
      File('${directory.path}/assistant.json').writeAsStringSync(
        jsonEncode({'url': 'http://127.0.0.1:${server!.port}'}),
      );
      final downloaded = Directory('${directory.path}/downloaded')
        ..createSync();
      final pages = [
        for (var i = 1; i <= 2; i++)
          File('${downloaded.path}/00$i.jpg')..writeAsBytesSync([i]),
      ];
      late BuildContext context;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            pageTranslateProviderGlitch.overrideWith(_Nova.new),
            pageTranslateOverrideProviderGlitch(7)
                .overrideWith(() => TitleTranslateFakeGlitch(7, _nova)),
            l10nLocaleStateProvider.overrideWith(_English.new),
          ],
          child: MaterialApp(
            builder: BotToastInit(),
            home: Builder(
              builder: (c) {
                context = c;
                return const SizedBox();
              },
            ),
          ),
        ),
      );
      void life(List<AppLifecycleState> states) =>
          states.forEach(tester.binding.handleAppLifecycleStateChanged);
      void background() => life([
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
      ]);
      void foreground() => life([
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]);
      life([AppLifecycleState.resumed]);
      final markers = Directory(
        '${directory.path}/glitch_translate/chapters-v2',
      );
      int marked() => markers.existsSync() ? markers.listSync().length : 0;
      var checks = 0, failAt = 0, leaveAfterPages = false;
      late Completer<void> gate;
      void watch() {
        if (leaveAfterPages &&
            downloadTranslateStatesGlitch.value.values.any(
              (state) => state.total == 2 && state.done == 2,
            )) {
          leaveAfterPages = false;
          background();
        }
      }

      downloadTranslateStatesGlitch.addListener(watch);
      addTearDown(() => downloadTranslateStatesGlitch.removeListener(watch));
      late Future<void> pending;
      Future<void> start(int id, {bool ios = true}) =>
          tester.runAsync(() async {
            pending = pretranslateChapterGlitch(
              context,
              Chapter(id: id, mangaId: 7, name: 'Ch $id')
                ..manga.value = _manga(ItemType.manga),
              ios: ios,
              find: (_) async =>
                  DownloadedChapter.fromPages(downloaded, pageFiles: pages),
              contextOf: (_) async {
                if (++checks == failAt) await gate.future;
                return 'context';
              },
            );
          });
      Future<void> settle() => tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 200)),
      );

      leaveAfterPages = true;
      await start(3);
      await until(tester, () => pagesSent == 2 && !leaveAfterPages);
      await settle();
      expect(checks, 1, reason: 'no marker check starts in the background');
      expect(marked(), 0);
      expect(
        downloadTranslateStatesGlitch.value[3]?.state,
        DownloadTranslateStateGlitch.running,
      );
      life([AppLifecycleState.hidden, AppLifecycleState.inactive]);
      await until(tester, () => marked() == 1);
      life([AppLifecycleState.resumed]);
      await tester.runAsync(() => pending);
      expect(checks, 2, reason: 'one check after returning');
      expect(pagesSent, 2, reason: 'pages are not translated again');
      expect(downloadTranslateStatesGlitch.value[3], isNull);

      leaveAfterPages = true;
      await start(4);
      await until(tester, () => pagesSent == 4 && !leaveAfterPages);
      await settle();
      cancelDownloadTranslateGlitch(4);
      await tester.runAsync(() => pending);
      foreground();
      await settle();
      expect(checks, 3, reason: 'a cancelled run never checks');
      expect(marked(), 1);
      expect(downloadTranslateOwnersGlitch, isEmpty);
      expect(downloadTranslateJobsGlitch, isEmpty);
      expect(downloadTranslateStatesGlitch.value[4], isNull);

      gate = Completer<void>();
      failAt = checks + 2;
      await start(5);
      await until(tester, () => checks == failAt);
      background();
      gate.completeError(const SocketException('suspended'));
      await settle();
      expect(checks, failAt);
      expect(
        downloadTranslateStatesGlitch.value[5]?.state,
        DownloadTranslateStateGlitch.running,
        reason: 'a check cut off by the background is held, not failed',
      );
      foreground();
      await tester.runAsync(() => pending);
      expect(checks, failAt + 1);
      expect(marked(), 2);
      expect(pagesSent, 6);

      leaveAfterPages = true;
      await start(6, ios: false);
      await tester.runAsync(() => pending);
      expect(leaveAfterPages, isFalse);
      expect(marked(), 3, reason: 'other platforms finish in the background');
      foreground();
      await tester.runAsync(() => server.close(force: true));
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    },
  );

  testWidgets(
    'device-free local translation (default OCR + OpenAI) translates ahead '
    'without an assistant address, and Apple Default stays local',
    (tester) async {
      const channel = MethodChannel('glitch/page_translate');
      var native = 0;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
        call,
      ) async {
        if (call.method == 'supported') return true;
        if (call.method == 'translate') {
          native++;
          return ['local'];
        }
        return [
          {'x': .1, 'y': .1, 'w': .2, 'h': .1, 'text': 'source'},
        ];
      });
      final endpoints = {...aiApiEndpointsGlitch};
      addTearDown(() {
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          channel,
          null,
        );
        aiApiEndpointsGlitch = endpoints;
        aiApiPresetKeyGlitch(null);
        downloadTranslateStatesGlitch.value = const {};
      });
      var translated = 0;
      final server = await tester.runAsync(() async {
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        server.listen((request) async {
          if (request.uri.path == '/v1/health') {
            request.response.statusCode = 404;
            await request.response.close();
            return;
          }
          await utf8.decoder.bind(request).join();
          translated++;
          request.response.write(
            jsonEncode({
              'status': 'completed',
              'output': [
                {
                  'type': 'message',
                  'content': [
                    {
                      'type': 'output_text',
                      'text': jsonEncode({
                        'segments': [
                          {'id': 0, 'text': 'translated'},
                        ],
                      }),
                    },
                  ],
                },
              ],
            }),
          );
          await request.response.close();
        });
        return server;
      });
      aiApiEndpointsGlitch['openai'] = Uri.parse(
        'http://127.0.0.1:${server!.port}/v1/',
      );
      aiApiPresetKeyGlitch('openai', 'sk-test');
      await tester.runAsync(() => Zone.root.run(aiApiSettingGlitch.load));
      final downloaded = Directory('${directory.path}/downloaded')
        ..createSync();
      final pages = [
        for (var i = 1; i <= 2; i++)
          File('${downloaded.path}/00$i.jpg')..writeAsBytesSync([i]),
      ];
      final chapter = Chapter(id: 3, mangaId: 7, name: 'Ch 1')
        ..manga.value = _manga(ItemType.manga);
      late BuildContext context;
      Future<void> pump(String translator, {bool unsupported = false}) async {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              if (unsupported)
                pageTranslateSupportedProviderGlitch.overrideWith(
                  (_) async => false,
                ),
              pageTranslateProviderGlitch.overrideWith(
                () => _Local(translator),
              ),
              pageTranslateOverrideProviderGlitch(7).overrideWith(
                () => TitleTranslateFakeGlitch(7, _Local(translator).value),
              ),
              l10nLocaleStateProvider.overrideWith(_English.new),
            ],
            child: MaterialApp(
              builder: BotToastInit(),
              home: Builder(
                builder: (c) {
                  context = c;
                  return const SizedBox();
                },
              ),
            ),
          ),
        );
      }

      Future<void> request() => pretranslateChapterGlitch(
        context,
        chapter,
        find: (_) async =>
            DownloadedChapter.fromPages(downloaded, pageFiles: pages),
      );
      await pump('openai');
      await tester.runAsync(request);
      await tester.pump();
      expect(downloadTranslateStatesGlitch.value[3], isNull);
      expect(translated, 2);
      final marker = await tester.runAsync(
        () async => downloadTranslationMarkerGlitch(
          3,
          source: 'ja',
          target: 'en',
          ocr: PageTranslateSettingGlitch.ocrPlatform,
          assistant: await downloadTranslationContextGlitch(
            const PageTranslateSettingGlitch(translator: 'openai'),
          ),
        ),
      );
      expect(marker!.existsSync(), isTrue);

      await pump('apple_intelligence', unsupported: true);
      var lookedUp = false;
      await tester.runAsync(
        () => pretranslateChapterGlitch(
          context,
          chapter,
          find: (_) async {
            lookedUp = true;
            return null;
          },
        ),
      );
      expect(lookedUp, isFalse);
      expect(downloadTranslateOwnersGlitch, isEmpty);
      await pump(PageTranslateSettingGlitch.translatorPlatform);
      await tester.runAsync(request);
      await tester.pump();
      if (Platform.isMacOS || Platform.isIOS) {
        expect(native, 2);
        await pump('apple_intelligence');
        await tester.runAsync(request);
        expect(native, 2);
      } else {
        await until(
          tester,
          () => find
              .textContaining('Default translation on this device')
              .evaluate()
              .isNotEmpty,
        );
      }
      expect(translated, 2);
      await tester.runAsync(() => server.close(force: true));
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    },
  );
}
