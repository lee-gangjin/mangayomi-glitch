import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/glitch/repositories/subtitle_translation_cache_glitch.dart';
import 'package:mangayomi/glitch/services/translate/ai_api_glitch.dart';
import 'package:mangayomi/glitch/services/translate/subtitle_document_glitch.dart';
import 'package:mangayomi/glitch/services/translate/subtitle_translation_glitch.dart';

class _Cache extends SubtitleTranslationCacheGlitch {
  _Cache(super.directory);

  Future<void>? pending;

  @override
  Future<void> write(String key, Map<String, String> values) =>
      pending = super.write(key, values);
}

void main() {
  late Directory directory;
  late _Cache cache;
  late SubtitleDocumentGlitch document;
  final key = 'a' * 64;
  setUp(() {
    directory = Directory.systemTemp.createTempSync('subtitle-test-');
    cache = _Cache(() async => directory);
    document = SubtitleDocumentGlitch.parse(
      List.generate(
        30,
        (i) =>
            '$i\n00:00:${i.toString().padLeft(2, '0')},000 --> 00:00:${(i + 1).toString().padLeft(2, '0')},000\nline $i\n',
      ).join('\n'),
    );
  });
  tearDown(() async {
    await cache.pending;
    await directory.delete(recursive: true);
  });

  Future<void> waitUntil(bool Function() condition) async {
    for (var i = 0; i < 100 && !condition(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    expect(condition(), true);
  }

  test('decoded cache survives starting before cues arrive', () async {
    final decoded = SubtitleDocumentGlitch.decoded([
      {'start': 0, 'end': 9, 'text': 'Hello'},
    ]);
    await cache.write(key, {decoded.cues.single.id: '안녕'});
    final session = SubtitleTranslationGlitch(
      document: SubtitleDocumentGlitch.decoded(const []),
      decoded: true,
      cacheKey: key,
      cache: cache,
      translate: (_, _) => throw StateError('cache miss'),
    );
    await session.load();
    session.document = decoded;
    session.update(Duration.zero);
    expect(session.translations[decoded.cues.single.id], '안녕');
    expect(session.error, null);
    session.dispose();
  });

  test('bounded forward translation is reused after backward seeking and reopening', () async {
    var calls = 0;
    final session = SubtitleTranslationGlitch(
      document: document,
      cacheKey: key,
      cache: cache,
      translate: (texts, _) async {
        calls++;
        expect(texts.length, lessThanOrEqualTo(9));
        return texts.map((s) => '번역 $s').toList();
      },
    );
    await session.load();
    session.update(const Duration(seconds: 20));
    await waitUntil(() => session.translations.length == 9);
    session.update(const Duration(seconds: 2));
    await waitUntil(() => session.translations.length == 18);
    session.update(const Duration(seconds: 20));
    expect(calls, 2);
    session.dispose();
    await cache.pending;
    final reopened = SubtitleTranslationGlitch(
      document: document,
      cacheKey: key,
      cache: cache,
      translate: (_, _) => throw StateError('cache miss'),
    );
    await reopened.load();
    reopened.update(const Duration(seconds: 20));
    expect(reopened.translations[document.cues[20].id], '번역 line 20');
    expect(reopened.error, null);
    reopened.dispose();
  });

  test('seek cancels old work and late completion never publishes', () async {
    final late = Completer<List<String>>();
    var cancelled = false, calls = 0;
    final session = SubtitleTranslationGlitch(
      document: document,
      cacheKey: key,
      cache: cache,
      translate: (texts, cancellation) {
        calls++;
        cancellation.listen(() => cancelled = true);
        return calls == 1
            ? late.future
            : Future.value(texts.map((s) => 'new $s').toList());
      },
    );
    session.update(const Duration(seconds: 20));
    session.update(const Duration(seconds: 1));
    expect(cancelled, true);
    late.complete(List.filled(9, 'stale'));
    await waitUntil(() => session.translations.isNotEmpty);
    expect(session.translations.values.any((v) => v == 'stale'), false);
    expect(session.translations.containsKey(document.cues[20].id), false);
    session.dispose();
  });

  test(
    'failure stays original without repeated calls until explicit retry',
    () async {
      var calls = 0;
      final session = SubtitleTranslationGlitch(
        document: document,
        cacheKey: key,
        cache: cache,
        translate: (texts, _) async {
          if (++calls == 1) throw StateError('offline');
          return texts.map((s) => 'ok $s').toList();
        },
      );
      session.update(Duration.zero);
      await waitUntil(() => session.error != null);
      for (var i = 0; i < 5; i++) {
        session.update(Duration.zero);
      }
      expect(calls, 1);
      expect(
        document.render(
          session.translations,
          SubtitleTranslationModeGlitch.translated,
        ),
        document.lines.join('\n'),
      );
      session.retry();
      await waitUntil(() => session.translations.isNotEmpty);
      expect(calls, 2);
      session.dispose();
    },
  );

  test('sync and speed use subtitle time and key isolates settings and credentials', () {
    expect(
      subtitlePositionGlitch(const Duration(seconds: 10), 2, 2),
      const Duration(seconds: 4),
    );
    expect(
      subtitlePositionGlitch(const Duration(seconds: 1), 2, 1),
      const Duration(seconds: -1),
    );
    final a = subtitleCacheKeyGlitch(
      'track',
      'source',
      'openai',
      const AiApiSettingGlitch(),
      'ja',
      'ko',
      'test-key',
    );
    for (final changed in [
      subtitleCacheKeyGlitch(
        'other',
        'source',
        'openai',
        const AiApiSettingGlitch(),
        'ja',
        'ko',
        'test-key',
      ),
      subtitleCacheKeyGlitch(
        'track',
        'changed',
        'openai',
        const AiApiSettingGlitch(),
        'ja',
        'ko',
        'test-key',
      ),
      subtitleCacheKeyGlitch(
        'track',
        'source',
        'claude',
        const AiApiSettingGlitch(),
        'ja',
        'ko',
        'test-key',
      ),
      subtitleCacheKeyGlitch(
        'track',
        'source',
        'openai',
        const AiApiSettingGlitch(mangaInstructions: 'new'),
        'ja',
        'ko',
        'test-key',
      ),
      subtitleCacheKeyGlitch(
        'track',
        'source',
        'openai',
        const AiApiSettingGlitch(animeInstructions: 'anime rule'),
        'ja',
        'ko',
        'test-key',
      ),
      subtitleCacheKeyGlitch(
        'track',
        'source',
        'openai',
        const AiApiSettingGlitch(),
        'ja',
        'ko',
        'other-key',
      ),
    ]) {
      expect(changed, isNot(a));
    }
    String keyFor(AiApiSettingGlitch setting) => subtitleCacheKeyGlitch(
      'track',
      'source',
      'openai',
      setting,
      'ja',
      'ko',
      'test-key',
    );
    const independent = AiApiSettingGlitch(animeInstructions: 'anime rule');
    expect(
      keyFor(independent),
      keyFor(
        independent.copyWith(
          mangaInstructions: 'changed manga',
          novelInstructions: 'changed novel',
        ),
      ),
    );
    expect(
      a,
      keyFor(
        const AiApiSettingGlitch(
          animeInstructions: aiApiDefaultAnimeInstructionsGlitch,
        ),
      ),
    );
  });
}
