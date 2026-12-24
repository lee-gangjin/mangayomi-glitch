import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:bot_toast/bot_toast.dart';
import 'package:flex_color_scheme/flex_color_scheme.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/glitch/modules/manga/detail/widgets/chapter_translate_mark_glitch.dart';
import 'package:mangayomi/glitch/modules/manga/download/pretranslate_request_glitch.dart';
import 'package:mangayomi/glitch/modules/more/download_queue/pretranslate_queue_glitch.dart';
import 'package:mangayomi/glitch/services/translate/assistant_client_glitch.dart';
import 'package:mangayomi/glitch/services/translate/download_translate_glitch.dart';
import 'package:mangayomi/glitch/services/translate/page_translate_glitch.dart';
import 'package:mangayomi/glitch/services/upscale/remote_upscale_glitch.dart';

import '../../../services/upscale/fake_assistant_token_glitch.dart';

import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/l10n/l10n_delegates.dart';
import 'package:mangayomi/main.dart' as app;
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/modules/more/download_queue/download_queue_screen.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/providers/storage_provider.dart';
import 'package:mangayomi/repositories/db_write_queue.dart';
import 'package:mangayomi/services/downloaded_chapter.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shiori/shiori.dart';

import '../../../services/translate/title_translate_fake_glitch.dart';
import '../../../repositories/settle_database_glitch.dart';

class _Paths extends PathProviderPlatform {
  _Paths(this.path);
  final String path;
  @override
  Future<String?> getApplicationSupportPath() async => path;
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

class _English extends L10nLocaleState {
  @override
  Locale build() => const Locale('en');
}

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
    directory = Directory.systemTemp.createTempSync('pretranslate_queue_');
    PathProviderPlatform.instance = _Paths(directory.path);
    RemoteUpscaleConfigStoreGlitch.reset();
    RemoteUpscaleConfigStoreGlitch.fileProvider = () async =>
        File('${directory.path}/assistant.json');
    app.isar = await StorageProvider().initDB(directory.path);
    app.isar.writeTxnSync(() => app.isar.settings.putSync(Settings()));
  });
  tearDown(() async {
    downloadTranslateStatesGlitch.value = const {};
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
    await tester.pumpAndSettle();
  }

  for (final code in ['guardrail', 'refusal']) {
    test('legacy $code keeps its reason without partial diagnostics', () {
      final message =
          'Apple Intelligence: $code {mode: plain, stage: generate}';
      expect(permanentTranslationFailureGlitch(message), isTrue);
      final progress = (
        state: DownloadTranslateStateGlitch.failed,
        done: 1,
        total: 2,
        error: downloadTranslateReasonGlitch(message),
      );
      expect(progress.error, 'Apple Intelligence: $code');
      expect(
        pretranslateStatusTextGlitch(progress, ko: true),
        contains(code == 'guardrail' ? '안전 제한' : '번역을 거부'),
      );
      expect(
        pretranslateStatusTextGlitch(progress, ko: false),
        contains(code == 'guardrail' ? 'safety limits' : 'declined'),
      );
    });
  }
  test('each state has its own queue label', () {
    DownloadTranslateProgressGlitch at(
      DownloadTranslateStateGlitch state, {
      int done = 0,
      int total = 0,
      String? error,
    }) => (state: state, done: done, total: total, error: error);
    String en(DownloadTranslateProgressGlitch p) =>
        pretranslateStatusTextGlitch(p, ko: false);
    expect(
      en(at(DownloadTranslateStateGlitch.queued)),
      'Translate ahead queued',
    );
    expect(en(at(DownloadTranslateStateGlitch.running)), 'Translating ahead');
    expect(
      en(at(DownloadTranslateStateGlitch.running, done: 25, total: 63)),
      'Translating ahead · 25/63 pages',
    );
    expect(
      pretranslateStatusTextGlitch(
        at(DownloadTranslateStateGlitch.running, done: 25, total: 63),
        ko: true,
      ),
      '미리 번역 · 25/63쪽',
    );
    expect(
      en(at(DownloadTranslateStateGlitch.paused, error: 'rate limited · 30s')),
      'Translate ahead paused · rate limited · 30s',
    );
    expect(
      en(at(DownloadTranslateStateGlitch.failed, total: 2, error: 'timeout')),
      'Translate ahead failed · 0/2 pages · timeout',
    );
  });

  testWidgets(
    'translate ahead appears in the download queue with page progress and '
    'no toast, cancel stops it, and finishing marks the chapter',
    (tester) async {
      final bodies = <Map<String, dynamic>>[];
      var hold = true;
      late final Completer<void> secondPage;
      final server = await tester.runAsync(() async {
        secondPage = Completer<void>();
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        server.listen((request) async {
          if (request.method == 'GET') {
            request.response.write('{"ok":true}');
            await request.response.close();
            return;
          }
          if (request.uri.path == '/v1/translate/manga') {
            await utf8.decoder.bind(request).join();
            request.response.write('{"texts":["translated"]}');
            await request.response.close();
            return;
          }
          final body = jsonDecode(await utf8.decoder.bind(request).join());
          bodies.add(body as Map<String, dynamic>);
          if (body['page'] == 1 && hold) await secondPage.future;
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
      final manga = Manga.fromJson({
        'id': 7,
        'favorite': true,
        'name': 'Work',
        'source': 'Src',
        'lang': 'ja',
        'status': 0,
        'itemType': 0,
      });
      final chapter = Chapter(id: 3, mangaId: 7, name: 'Ch 1')
        ..manga.value = manga;
      app.isar.writeTxnSync(() {
        app.isar.mangas.putSync(manga);
        app.isar.chapters.putSync(chapter);
        chapter.manga.saveSync();
      });
      await tester.runAsync(
        () => Zone.root.run(RemoteUpscaleConfigStoreGlitch.read),
      );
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
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            theme: buildShioriTheme(
              brightness: Brightness.light,
              colors: FlexColor.schemesList[2].light,
              tintSurfaces: false,
              blendLevel: 10,
              density: ShioriDensity.phone,
            ),
            home: Builder(
              builder: (c) {
                context = c;
                return Scaffold(
                  body: Column(
                    children: [
                      const Expanded(child: DownloadQueueScreen()),
                      ChapterTranslateMarkGlitch(
                        chapter: chapter,
                        manga: manga,
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      );
      await until(
        tester,
        () => find.text('No downloads').evaluate().isNotEmpty,
      );

      Future<void> request() => pretranslateChapterGlitch(
        context,
        chapter,
        find: (_) async =>
            DownloadedChapter.fromPages(downloaded, pageFiles: pages),
      );
      late Future<void> pending;
      await tester.runAsync(() async {
        pending = request();
      });
      await until(
        tester,
        () => find.text('Translating ahead · 1/2 pages').evaluate().isNotEmpty,
      );
      await until(tester, () => bodies.length == 2);
      expect(find.text('No downloads'), findsNothing);
      expect(find.text('Work'), findsOneWidget);
      expect(find.text('Ch 1'), findsOneWidget);
      expect(find.byIcon(Symbols.translate_rounded), findsNWidgets(2));
      expect(find.text(' 1/2'), findsOneWidget, reason: 'chapter row count');
      expect(find.textContaining('Ch 1 · 1/2'), findsNothing, reason: 'toast');
      expect(find.byType(ShioriProgressBar), findsOneWidget);

      await tester.tap(find.byType(ShioriMenuButton));
      await tester.pumpAndSettle();
      expect(find.text('Retry'), findsNothing);
      await tester.tap(find.text('Cancel'));
      await until(tester, () => downloadTranslateStatesGlitch.value.isEmpty);
      await tester.runAsync(() => pending);
      await tester.pump();
      expect(downloadTranslateStatesGlitch.value, isEmpty);
      expect(bodies, hasLength(2));
      expect(find.text('No downloads'), findsOneWidget);
      expect(downloadTranslateOwnersGlitch, isEmpty);
      hold = false;
      secondPage.complete();

      await tester.runAsync(request);
      expect(bodies, hasLength(3), reason: 'the cancelled page is sent again');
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
      await until(
        tester,
        () => find.bySemanticsLabel('Translated').evaluate().isNotEmpty,
      );
      expect(downloadTranslateStatesGlitch.value, isEmpty);
      expect(find.text('No downloads'), findsOneWidget);
      expect(find.textContaining('ahead'), findsNothing, reason: 'toast');

      await tester.runAsync(() => server.close(force: true));
      pages.first.writeAsBytesSync([9]);
      await tester.runAsync(request);
      await until(
        tester,
        () => find
            .textContaining('Translate ahead failed · 0/2 pages · ')
            .evaluate()
            .isNotEmpty,
      );
      expect(find.bySemanticsLabel('Translation failed'), findsOneWidget);
      await tester.tap(find.byType(ShioriMenuButton));
      await tester.pumpAndSettle();
      expect(find.text('Retry'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await until(tester, () => downloadTranslateStatesGlitch.value.isEmpty);
      expect(find.text('No downloads'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await settleDatabaseGlitch(tester);
    },
  );
}
