import 'dart:convert';
import 'dart:io';

import 'package:bot_toast/bot_toast.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/main.dart' as app;
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/providers/storage_provider.dart';
import 'package:mangayomi/modules/reader_common/translation_cache_manager_glitch.dart';
import 'package:mangayomi/providers/novel_translation_queue_glitch.dart';
import 'package:mangayomi/repositories/novel_translation_store_glitch.dart';
import 'package:mangayomi/repositories/page_translation_cache_glitch.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shiori/shiori.dart';

class _Paths extends PathProviderPlatform {
  _Paths(this.path);
  final String path;
  @override
  Future<String?> getApplicationSupportPath() async => path;
}

class _Queue extends NovelTranslationQueueGlitch {
  final calls = <(int?, int?)>[];
  @override
  Future<List<NovelTranslationJobGlitch>> build() async => [];
  @override
  Future<void> clearCache({int? mangaId, int? chapterId}) async {
    calls.add((mangaId, chapterId));
  }
}

void main() {
  late Directory dir;
  late PathProviderPlatform previous;
  late Isar db;
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await Isar.initializeIsarCore(download: true);
  });
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('translation-manager');
    previous = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _Paths(dir.path);
    db = await StorageProvider().initDB(dir.path);
    app.isar = db;
  });
  tearDown(() async {
    PathProviderPlatform.instance = previous;
    await db.close(deleteFromDisk: true);
    await dir.delete(recursive: true);
  });
  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    for (
      var i = 0;
      i < 1000 && find.byType(ShioriProgressBar).evaluate().isNotEmpty;
      i++
    ) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.byType(ShioriProgressBar), findsNothing);
  }

  Finder row(String title) =>
      find.byWidgetPredicate((v) => v is ShioriSettingRow && v.title == title);
  Future<void> remove(
    WidgetTester tester,
    String title, {
    bool cancel = false,
  }) async {
    await tester.tap(
      find.descendant(of: row(title), matching: find.byType(IconButton)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text(cancel ? 'Cancel' : 'Delete').last);
    await settle(tester);
  }

  testWidgets('series and chapter deletion preserve shared and legacy caches', (
    tester,
  ) async {
    final queue = _Queue();
    late File shared, own, legacy;
    await tester.runAsync(() async {
      Manga manga(int id, String name) => Manga(
        source: 'src',
        sourceId: 1,
        lang: 'en',
        link: '/$id',
        name: name,
        author: '',
        artist: '',
        genre: [],
        imageUrl: '',
        status: Status.unknown,
        description: '',
      )..id = id;
      db.writeTxnSync(() {
        db.mangas.putAllSync([manga(1, 'Series A'), manga(3, 'Series B')]);
        db.chapters.putAllSync([
          Chapter(id: 2, mangaId: 1, name: 'Chapter A'),
          Chapter(id: 5, mangaId: 1, name: 'Chapter C'),
          Chapter(id: 4, mangaId: 3, name: 'Chapter B'),
        ]);
      });
      shared = File('${dir.path}/glitch_translate/${'a' * 64}.json');
      own = File('${dir.path}/glitch_translate/${'b' * 64}.json');
      legacy = File('${dir.path}/glitch_translate/${'c' * 64}.json');
      for (final entry in [(shared, '1:2'), (own, '1:5')]) {
        await pageTranslationCacheGlitch.write(
          entry.$1,
          entry.$2,
          pageTranslationCacheGlitch.version(entry.$2),
          () async {
            await entry.$1.writeAsString('[]');
          },
        );
      }
      await pageTranslationCacheGlitch.read(
        shared,
        '3:4',
        pageTranslationCacheGlitch.version('3:4'),
        shared.readAsString,
      );
      await legacy.writeAsString('[]');
      await File('${dir.path}/glitch_novel_translations_v1/3/unknown.json')
          .create(recursive: true);
      await File('${dir.path}/glitch_translate/downloads_baseline.json')
          .writeAsString('[99]');
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          novelTranslationQueueProviderGlitch.overrideWith(() => queue),
          novelTranslationStoreProviderGlitch.overrideWithValue(
            NovelTranslationStoreGlitch(() async => dir),
          ),
        ],
        child: MaterialApp(
          builder: BotToastInit(),
          home: const TranslationCacheManagerGlitch(),
        ),
      ),
    );
    await settle(tester);
    expect(find.text('Series A'), findsOneWidget);
    expect(find.text('Unclassified cache'), findsOneWidget);
    await tester.tap(find.text('Series A'));
    await tester.pumpAndSettle();
    await remove(tester, 'Chapter A', cancel: true);
    expect(queue.calls, isEmpty);
    await remove(tester, 'Chapter A');
    expect(queue.calls, [(1, 2)]);
    expect(
      jsonDecode(
        File('${dir.path}/glitch_translate/downloads_baseline.json')
            .readAsStringSync(),
      ),
      [99, 2],
    );
    expect(shared.existsSync(), isTrue);
    expect(find.text('Could not read the cache list.'), findsNothing);
    expect(
      find.text('Chapter A'),
      findsNothing,
      reason: 'deleted chapter must disappear after refresh',
    );
    expect(find.text('Chapter C'), findsOneWidget);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    await remove(tester, 'Series A');
    expect(queue.calls, [(1, 2), (1, null)]);
    expect(
      jsonDecode(
        File('${dir.path}/glitch_translate/downloads_baseline.json')
            .readAsStringSync(),
      ),
      containsAll([99, 2, 5]),
    );
    expect(own.existsSync(), isFalse);
    expect(shared.existsSync(), isTrue);
    expect(legacy.existsSync(), isTrue);
    expect(find.text('Series A'), findsNothing);
    expect(find.text('Series B'), findsOneWidget);
    await tester.tap(find.text('Unclassified cache'));
    await tester.pumpAndSettle();
    expect(find.text('novel/3/unknown.json'), findsOneWidget);
    await remove(tester, 'novel/3/unknown.json');
    expect(
      File('${dir.path}/glitch_novel_translations_v1/3/unknown.json')
          .existsSync(),
      isFalse,
    );
    expect(legacy.existsSync(), isTrue);
    await remove(tester, '${'c' * 64}.json');
    expect(legacy.existsSync(), isFalse);
    expect(shared.existsSync(), isTrue);
    expect(db.mangas.countSync(), 2);
    expect(db.chapters.countSync(), 3);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    for (final broken in [false, true]) {
      final cacheDirectory = Directory('${dir.path}/glitch_translate');
      if (cacheDirectory.existsSync()) {
        cacheDirectory.deleteSync(recursive: true);
      }
      if (broken) {
        File('${dir.path}/glitch_translate/${'d' * 64}.json')
            .createSync(recursive: true);
        File('${dir.path}/glitch_translate/owners-v1/${'d' * 64}.json')
          ..createSync(recursive: true)
          ..writeAsStringSync('{invalid');
      }
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            novelTranslationStoreProviderGlitch.overrideWithValue(
              NovelTranslationStoreGlitch(() async => dir),
            ),
          ],
          child: MaterialApp(home: const TranslationCacheManagerGlitch()),
        ),
      );
      await settle(tester);
      expect(
        find.text(
          broken ? 'Could not read the cache list.' : 'No cached translations.',
        ),
        findsOneWidget,
      );
      expect(find.byTooltip('Delete'), findsNothing);
      if (broken) {
        expect(
          File('${dir.path}/glitch_translate/owners-v1/${'d' * 64}.json')
              .readAsStringSync(),
          '{invalid',
        );
      }
      await tester.pumpWidget(const SizedBox());
    }
  });
}
