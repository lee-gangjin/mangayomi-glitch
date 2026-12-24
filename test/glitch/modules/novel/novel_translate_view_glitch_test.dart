import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/glitch/providers/novel_translation_queue_glitch.dart';
import 'package:mangayomi/glitch/repositories/novel_translation_store_glitch.dart';

import 'package:flutter/services.dart';
import 'package:mangayomi/glitch/services/translate/novel_translate_glitch.dart';

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:bot_toast/bot_toast.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/glitch/modules/novel/novel_translate_view_glitch.dart';
import 'package:mangayomi/glitch/services/translate/page_translate_glitch.dart';
import 'package:mangayomi/glitch/services/upscale/remote_upscale_glitch.dart';
import 'package:mangayomi/models/chapter.dart';

import '../../services/translate/title_translate_fake_glitch.dart';

class _Setting extends PageTranslateNotifierGlitch {
  @override
  Future<PageTranslateSettingGlitch> build() async =>
      const PageTranslateSettingGlitch(
        enabled: true,
        source: 'ja',
        target: 'ko',
        ocr: 'assistant:nova',
      );
  @override
  Future<void> set(PageTranslateSettingGlitch value) async =>
      state = AsyncData(value);
}

class _Assistant extends RemoteUpscaleConfigNotifierGlitch {
  _Assistant(this.url);
  final String url;
  @override
  Future<RemoteUpscaleConfigGlitch> build() async =>
      RemoteUpscaleConfigGlitch(url: url);
}

class _Queue extends NovelTranslationQueueGlitch {
  _Queue([this.job]);
  final NovelTranslationJobGlitch? job;
  @override
  Future<List<NovelTranslationJobGlitch>> build() async => [?job];
}

void main() {
  testWidgets(
    'a queued Apple novel opens a valid offline cache after restart',
    (tester) async {
      final directory = await tester.runAsync(
        () => Directory.systemTemp.createTemp('novel-offline-'),
      );
      final chapter =
          Chapter(id: 1, mangaId: 2, name: 'chapter', url: 'chapter')
            ..manga.value = Manga.fromJson({
              'id': 2,
              'name': 'novel',
              'source': 'test',
              'lang': 'ja',
              'link': '/series',
              'itemType': 2,
              'status': 0,
              'sourceId': 1,
              'favorite': true,
            });
      final job = novelTranslationJobGlitch(chapter, 'ja', 'ko')!;
      final context = (await novelContextGlitch(
        chapter,
        'platform',
        'ja',
        'ko',
        '',
        '',
        false,
      )).key;
      await tester.runAsync(
        () =>
            NovelTranslationStoreGlitch(() async => directory!)
                .save(job, 'original', 'saved', context: context),
      );
      const channel = MethodChannel('glitch/page_translate');
      final calls = <String>[];
      var installed = false;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
        call,
      ) async {
        calls.add(call.method);
        if (call.method == 'installed') return installed;
        return ['local'];
      });
      final container = ProviderContainer(
        overrides: [
          appleDefaultTranslationProviderGlitch.overrideWith((_) async => true),
          pageTranslateProviderGlitch.overrideWith(_Setting.new),
          pageTranslateOverrideProviderGlitch(2).overrideWith(
            () => TitleTranslateFakeGlitch(
              2,
              const PageTranslateSettingGlitch(
                enabled: true,
                source: 'ja',
                target: 'ko',
                translator: 'platform',
              ),
            ),
          ),
          novelTranslationStoreProviderGlitch.overrideWithValue(
            NovelTranslationStoreGlitch(() async => directory!),
          ),
          novelTranslationQueueProviderGlitch.overrideWith(() => _Queue(job)),
        ],
      );
      addTearDown(() async {
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          channel,
          null,
        );
        container.dispose();
        await directory!.delete(recursive: true);
      });
      await container.read(novelTranslationQueueProviderGlitch.future);
      Future<void> open(String html, String expected) async {
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              home: NovelTranslateViewGlitch(
                chapter: chapter,
                html: html,
                background: true,
                builder: (body) => Text(body!),
              ),
            ),
          ),
        );
        for (
          var i = 0;
          i < 200 && find.textContaining(expected).evaluate().isEmpty;
          i++
        ) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 5)),
          );
          await tester.pump();
        }
        expect(find.textContaining(expected), findsOneWidget);
      }

      await open('original', 'saved');
      expect(calls, isEmpty);
      await open('changed', 'changed');
      for (var i = 0; i < 200 && calls.isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 5)),
        );
        await tester.pump();
      }
      expect(calls, ['installed']);
      installed = true;
      await open('new', 'local');
      expect(calls, ['installed', 'installed', 'translate']);
    },
  );

  for (final resetCache in [false, true]) {
    testWidgets(
      'persists undownloaded chapters and ignores results canceled by ${resetCache ? 'cache reset' : 'settings'}',
      (tester) async {
        final previousHttp = HttpOverrides.current;
        HttpOverrides.global = null;
        final release = Completer<void>();
        var requests = 0, allRequests = 0;
        final server = await tester.runAsync(() async {
          final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
          server.listen((request) async {
            allRequests++;
            if (request.method == 'GET') {
              request.response.write('{"ok":true}');
              await request.response.close();
              return;
            }
            final body = jsonDecode(await utf8.decoder.bind(request).join());
            requests++;
            if (requests > 1) await release.future;
            request.response.write(
              jsonEncode({
                'texts': (body['texts'] as List)
                    .map((text) => 'translated $text')
                    .toList(),
              }),
            );
            try {
              await request.response.close();
            } catch (_) {}
          });
          return server;
        });
        final directory = await tester.runAsync(
          () => Directory.systemTemp.createTemp('novel-reader-cache-'),
        );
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
        final chapter = Chapter(
          id: 1,
          mangaId: 2,
          name: 'chapter',
          url: 'chapter',
        )..manga.value = manga;
        final container = ProviderContainer(
          overrides: [
            novelTranslationStoreProviderGlitch.overrideWithValue(
              NovelTranslationStoreGlitch(() async => directory!),
            ),
            pageTranslateOverrideProviderGlitch(2).overrideWith(
              () => TitleTranslateFakeGlitch(
                2,
                const PageTranslateSettingGlitch(
                  enabled: true,
                  source: 'ja',
                  target: 'ko',
                  ocr: 'assistant:nova',
                ),
              ),
            ),
            novelTranslationQueueProviderGlitch.overrideWith(_Queue.new),
            pageTranslateProviderGlitch.overrideWith(_Setting.new),
            remoteUpscaleConfigProviderGlitch.overrideWith(
              () => _Assistant('http://127.0.0.1:${server!.port}'),
            ),
          ],
        );
        final html = ValueNotifier('<p>first</p>');
        var readyForTts = false;
        addTearDown(() async {
          if (!release.isCompleted) release.complete();
          await server!.close(force: true);
          container.dispose();
          html.dispose();
          HttpOverrides.global = previousHttp;
          await directory!.delete(recursive: true);
        });
        await container.read(pageTranslateProviderGlitch.future);
        await container.read(remoteUpscaleConfigProviderGlitch.future);
        Widget view(int mount) => UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            builder: BotToastInit(),
            home: ValueListenableBuilder(
              valueListenable: html,
              builder: (context, value, _) => NovelTranslateViewGlitch(
                key: ValueKey(mount),
                background: mount <= 0,
                cacheOnly: mount < 0,
                chapter: chapter,
                html: value,
                onReady: (ready, _) => readyForTts = ready,
                builder: (text) =>
                    Text(text ?? 'loading', key: const ValueKey('body')),
              ),
            ),
          ),
        );
        await tester.pumpWidget(view(-1));
        Future<void> tick() async {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await tester.pump();
        }

        String body() =>
            tester.widget<Text>(find.byKey(const ValueKey('body'))).data!;
        expect(body(), '<p>first</p>');
        for (var i = 0; i < 40; i++) {
          await tick();
        }
        expect(allRequests, 0);
        expect(readyForTts, isFalse);
        expect(requests, 0);
        await tester.pumpWidget(view(0));
        for (var i = 0; i < 2000 && !body().contains('translated'); i++) {
          await tick();
        }
        expect(
          body(),
          contains('translated first'),
          reason:
              'Translation must finish network and disk IO ($requests requests)',
        );
        expect(readyForTts, isTrue);
        final setting = container
            .read(pageTranslateOverrideProviderGlitch(2))
            .requireValue!;
        final notifier = container.read(
          pageTranslateOverrideProviderGlitch(2).notifier,
        );
        await notifier.set(setting.copyWith(enabled: false));
        await tester.pump();
        expect(body(), '<p>first</p>');
        await notifier.set(setting);
        await tester.pump();
        expect(body(), contains('translated first'));
        expect(requests, 1);
        await tester.pumpWidget(view(1));
        expect(body(), contains('translated first'));
        for (var i = 0; i < 2000 && !body().contains('translated'); i++) {
          await tick();
        }
        expect(body(), contains('translated first'));
        expect(requests, 1);
        html.value = '<p>second</p>';
        await tester.pump();
        for (var i = 0; i < 2000 && requests < 2; i++) {
          await tick();
        }
        expect(requests, 2);
        expect(body(), '<p>second</p>');
        expect(readyForTts, isFalse);
        final store = container.read(novelTranslationStoreProviderGlitch);
        if (resetCache) {
          await tester.runAsync(() => store.clear(mangaId: 2));
        } else {
          await notifier.set(setting.copyWith(enabled: false));
        }
        await tester.pump();
        release.complete();
        for (var i = 0; i < 5; i++) {
          await tick();
        }
        expect(body(), '<p>second</p>');
        if (resetCache) {
          final job = NovelTranslationJobGlitch.forChapter(
            chapter,
            manga,
            'ja',
            'ko',
          );
          expect(await tester.runAsync(() => store.contains(job)), isFalse);
          expect(requests, 2);
          await tester.pumpWidget(view(2));
          for (var i = 0; i < 2000 && !body().contains('translated'); i++) {
            await tick();
          }
          expect(body(), contains('translated second'));
          expect(requests, 3);
          await tester.runAsync(() => store.clear());
          await tester.pump();
          expect(body(), '<p>second</p>');
          for (var i = 0; i < 5; i++) {
            await tick();
          }
          expect(requests, 3);
        }
        await tester.pumpWidget(const SizedBox());
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );
  }
}
