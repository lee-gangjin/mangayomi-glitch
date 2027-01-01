import 'package:mangayomi/services/translate/assistant_context_glitch.dart';
import 'package:mangayomi/repositories/page_translation_cache_glitch.dart';
import 'package:path_provider/path_provider.dart';

import 'dart:convert';
import 'dart:io';

import 'package:bot_toast/bot_toast.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/modules/manga/download/providers/downloads_glitch.dart';
import 'package:mangayomi/modules/manga/reader/page_translate_overlay_glitch.dart';
import 'package:mangayomi/modules/manga/reader/translate_prefetch_glitch.dart';
import 'package:mangayomi/modules/manga/reader/translate_status_glitch.dart';
import 'package:mangayomi/providers/download_translate_setting_glitch.dart';
import 'package:mangayomi/services/translate/assistant_client_glitch.dart';
import 'package:mangayomi/services/translate/assistant_ocr_glitch.dart';
import 'package:mangayomi/services/translate/download_translate_glitch.dart';
import 'package:mangayomi/services/translate/page_translate_glitch.dart';
import 'package:mangayomi/services/upscale/remote_upscale_glitch.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/modules/manga/reader/subsampling_scale_image_view/subsampling_scale_image_view.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/providers/reader_state_provider.dart';
import 'package:mangayomi/services/downloaded_chapter.dart';
import 'package:mangayomi/services/reader/u_chap_data_preload.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import 'title_translate_fake_glitch.dart';

class _Paths extends PathProviderPlatform {
  _Paths(this.path);
  final String path;
  @override
  Future<String?> getApplicationSupportPath() async => path;
}

const _setting = PageTranslateSettingGlitch(
  enabled: true,
  source: 'ja',
  target: 'en',
  ocr: 'assistant:nova',
);

class _Nova extends PageTranslateNotifierGlitch {
  @override
  Future<PageTranslateSettingGlitch> build() async => _setting;
}

class _English extends L10nLocaleState {
  @override
  Locale build() => const Locale('en');
}

class _Crop extends CropBordersState {
  @override
  bool build() => false;
}

class _Controller extends SubsamplingScaleImageViewController {
  @override
  bool get isReady => true;
  @override
  Size get imageSize => const Size(400, 600);
  @override
  double get scale => 1;
  @override
  Offset get translation => Offset.zero;
}

void main() {
  setUp(() {
    pageTranslationCacheGlitch = PageTranslationCacheGlitch(
      getApplicationSupportDirectory,
    );
  });
  testWidgets(
    'the overlay, the translate-ahead queue, the download runner and the '
    'delegation request name a nameless chapter and its pages alike',
    (tester) async {
      final directory = Directory.systemTemp.createTempSync('delegation-key');
      final previousPaths = PathProviderPlatform.instance;
      final previousConfig = RemoteUpscaleConfigStoreGlitch.current;
      final previousHttp = HttpOverrides.current;
      HttpOverrides.global = null;
      PathProviderPlatform.instance = _Paths(directory.path);
      final bodies = <Map<String, dynamic>>[];
      final server = await tester.runAsync(() async {
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        server.listen((request) async {
          if (request.uri.path == '/v1/health') {
            request.response.statusCode = 404;
            await request.response.close();
            return;
          }
          final body = jsonDecode(await utf8.decoder.bind(request).join());
          if (request.uri.path == '/v1/ocr/page') {
            bodies.add(body as Map<String, dynamic>);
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
          } else {
            request.response.write(
              jsonEncode({
                'texts': ['translated'],
              }),
            );
          }
          await request.response.close();
        });
        return server;
      });
      addTearDown(() async {
        await server!.close(force: true);
        assistantClientResetGlitch();
        PathProviderPlatform.instance = previousPaths;
        RemoteUpscaleConfigStoreGlitch.current = previousConfig;
        HttpOverrides.global = previousHttp;
        directory.deleteSync(recursive: true);
      });
      RemoteUpscaleConfigStoreGlitch.current = RemoteUpscaleConfigGlitch(
        url: 'http://127.0.0.1:${server!.port}',
      );
      final manga = Manga(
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
        itemType: ItemType.manga,
      )..id = 7;
      final chapter = Chapter(
        id: 3,
        mangaId: 7,
        name: '',
        url: 'https://src.example/gallery/1',
      )..manga.value = manga;
      File page(String name, int byte) =>
          File('${directory.path}/$name')..writeAsBytesSync([byte]);
      final shown = UChapDataPreload(
        chapter,
        null,
        null,
        true,
        null,
        3,
        null,
        5,
        localImagePath: page('shown.png', 9).path,
      );
      final ahead = UChapDataPreload(
        chapter,
        null,
        null,
        true,
        null,
        4,
        null,
        6,
        localImagePath: page('ahead.png', 8).path,
      );
      final controller = _Controller();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            pageTranslateProviderGlitch.overrideWith(_Nova.new),
            pageTranslateOverrideProviderGlitch(7)
                .overrideWith(() => TitleTranslateFakeGlitch(7, _setting)),
            cropBordersStateProvider.overrideWith(_Crop.new),
          ],
          child: MaterialApp(
            builder: BotToastInit(),
            home: PageTranslateOverlayGlitch(
              data: shown,
              image: FileImage(File(shown.localImagePath!)),
              visible: true,
              controller: controller,
            ),
          ),
        ),
      );
      Future<void> until(bool Function() done) async {
        for (var i = 0; i < 1000 && !done(); i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await tester.pump();
        }
        expect(done(), isTrue);
      }

      await until(() => find.text('translated').evaluate().isNotEmpty);
      await tester.pumpWidget(const SizedBox());
      await tester.pump();

      final queue = TranslatePrefetchGlitch()
        ..configure(
          amount: 2,
          setting: _setting,
          locale: const Locale('en'),
          start: 3,
        );
      queue.maybeAdd(
        index: 4,
        startIdx: 3,
        path: ahead.localImagePath,
        page: ahead,
      );
      await until(
        () =>
            bodies.length == 2 &&
            translateQueueStatusGlitch.value.contains(
              TranslateStageGlitch.ready,
            ),
      );
      queue.reset();

      final downloaded = Directory('${directory.path}/downloaded')
        ..createSync();
      final pages = [
        for (var i = 1; i <= 2; i++)
          File('${downloaded.path}/00$i.jpg')..writeAsBytesSync([2 + i]),
      ];
      var translated = false;
      final translating = translateDownloadedChapterGlitch(
        chapter: chapter,
        downloaded: DownloadedChapter.fromPages(downloaded, pageFiles: pages),
        setting: _setting,
        locale: const Locale('en'),
        archivePages: (_) async => throw StateError('no archive'),
        translate: translatePageGlitch,
      ).whenComplete(() => translated = true);
      await until(() => translated);
      await translating;
      expect(bodies, hasLength(4));

      final container = ProviderContainer(
        overrides: [
          pageTranslateProviderGlitch.overrideWith(_Nova.new),
          pageTranslateOverrideProviderGlitch(7)
              .overrideWith(() => TitleTranslateFakeGlitch(7, _setting)),
          l10nLocaleStateProvider.overrideWith(_English.new),
        ],
      );
      addTearDown(container.dispose);
      resetAssistantContextHealthGlitch();
      final (request, aheadOff) = (await tester.runAsync(
        () async => (
          await downloadTranslateRequestGlitch(container, chapter, manga),
          await DownloadTranslateSettingGlitch.read(),
        ),
      ))!;
      expect(aheadOff, isFalse, reason: 'translate-ahead stays off');
      expect(request, isNotNull);
      expect(request!.series, 'Src/Work');
      expect(request.chapter, chapter.url);

      for (final body in bodies) {
        expect(body['series'], assistantNameGlitch(request.series));
        expect(body['chapter'], assistantNameGlitch(request.chapter));
        expect(body['target'], isNull);
      }
      expect([for (final body in bodies) body['page']], [3, 4, 0, 1]);
    },
  );
}
