import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/glitch/modules/novel/utils/novel_prepared_chapter_glitch.dart';
import 'package:mangayomi/glitch/providers/novel_translation_queue_glitch.dart';
import 'package:mangayomi/glitch/repositories/novel_translation_store_glitch.dart';
import 'package:mangayomi/glitch/services/translate/page_translate_glitch.dart';
import 'package:mangayomi/glitch/services/upscale/remote_upscale_glitch.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/providers/l10n_providers.dart';

import '../../../services/translate/title_translate_fake_glitch.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/glitch/modules/novel/tts/novel_tts_background_glitch.dart';
import 'package:mangayomi/models/chapter.dart';

class _Setting extends PageTranslateNotifierGlitch {
  @override
  Future<PageTranslateSettingGlitch> build() async =>
      const PageTranslateSettingGlitch();
}

class _Assistant extends RemoteUpscaleConfigNotifierGlitch {
  _Assistant(this.url);
  final String url;
  @override
  Future<RemoteUpscaleConfigGlitch> build() async =>
      RemoteUpscaleConfigGlitch(url: url);
}

void main() {
  final chapters = [
    for (var i = 0; i < 3; i++)
      Chapter(mangaId: 1, name: 'Chapter $i')..id = i + 1,
  ];
  late List<String> events;
  late Completer<void>? gate;

  NovelTtsBackgroundGlitch background() => NovelTtsBackgroundGlitch(
    next: (from) => from.id! < chapters.length ? chapters[from.id!] : null,
    html: (chapter) async {
      await gate?.future;
      return '<p>${chapter.name}</p>';
    },
    finished: (chapter) => events.add('finished ${chapter.id}'),
    started: (chapter) => events.add('started ${chapter.id}'),
  );

  setUp(() {
    events = [];
    gate = null;
  });

  test('each advance reads on from the chapter last spoken', () async {
    final away = background();
    expect(await away.advance(chapters[0]), '<p>Chapter 1</p>');
    expect(away.chapter, chapters[1]);
    expect(await away.advance(chapters[0]), '<p>Chapter 2</p>');
    expect(away.chapter, chapters[2]);
    expect(events, ['finished 1', 'started 2', 'finished 2', 'started 3']);
    expect(await away.advance(chapters[0]), isNull);
    expect(away.chapter, chapters[2]);
    expect(events, hasLength(4));
  });

  test('a cancel while the text loads leaves the chapter as it was', () async {
    gate = Completer<void>();
    final away = background();
    final pending = away.advance(chapters[0]);
    away.cancel();
    gate!.complete();
    expect(await pending, isNull);
    expect(away.chapter, isNull);
    expect(events, isEmpty);
  });

  test('a failed load is passed on and nothing moves', () async {
    final away = NovelTtsBackgroundGlitch(
      next: (_) => chapters[1],
      html: (_) async => throw StateError('load failed'),
      finished: (_) => fail('unexpected'),
      started: (_) => fail('unexpected'),
    );
    await expectLater(away.advance(chapters[0]), throwsStateError);
    expect(away.chapter, isNull);
  });

  for (final enabled in [true, false]) {
    test(
      'the next chapter is fetched ${enabled ? 'translated and kept' : 'as it is'} '
      'without the reader',
      () async {
        final previousHttp = HttpOverrides.current;
        HttpOverrides.global = null;
        var posts = 0;
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        server.listen((request) async {
          if (request.method == 'GET') {
            request.response.write('{"ok":true}');
          } else {
            posts++;
            final body = jsonDecode(await utf8.decoder.bind(request).join());
            request.response.write(
              jsonEncode({
                'texts': [for (final text in body['texts']) 'translated $text'],
              }),
            );
          }
          await request.response.close();
        });
        final directory = await Directory.systemTemp.createTemp('novel-tts-');
        final manga = Manga.fromJson({
          'id': 2,
          'name': 'novel',
          'favorite': true,
          'status': 0,
          'itemType': 2,
          'sourceId': 1,
          'source': 'test',
          'lang': 'ja',
          'link': 'series',
        });
        final chapter = Chapter(id: 1, mangaId: 2, name: 'chapter', url: 'c')
          ..manga.value = manga;
        final container = ProviderContainer(
          overrides: [
            novelChapterContentProviderGlitch.overrideWith(
              (ref, id) async => ('<p>first</p>', null),
            ),
            novelTranslationStoreProviderGlitch.overrideWithValue(
              NovelTranslationStoreGlitch(() async => directory),
            ),
            pageTranslateOverrideProviderGlitch(2).overrideWith(
              () => TitleTranslateFakeGlitch(
                2,
                PageTranslateSettingGlitch(
                  enabled: enabled,
                  source: 'ja',
                  target: 'ko',
                  ocr: 'assistant:nova',
                ),
              ),
            ),
            pageTranslateProviderGlitch.overrideWith(_Setting.new),
            remoteUpscaleConfigProviderGlitch.overrideWith(
              () => _Assistant('http://127.0.0.1:${server.port}'),
            ),
            l10nLocaleStateProvider.overrideWithBuild(
              (ref, notifier) => const Locale('ko'),
            ),
          ],
        );
        addTearDown(() async {
          container.dispose();
          await server.close(force: true);
          HttpOverrides.global = previousHttp;
          await directory.delete(recursive: true);
        });
        final expected = enabled
            ? contains('translated first')
            : '<p>first</p>';
        expect(await novelTtsHtmlGlitch(container, chapter), expected);
        expect(await novelTtsHtmlGlitch(container, chapter), expected);
        expect(posts, enabled ? 1 : 0);
      },
    );
  }
}
