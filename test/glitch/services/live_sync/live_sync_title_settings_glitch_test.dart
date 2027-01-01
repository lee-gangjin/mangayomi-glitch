import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/models/live_sync_record_glitch.dart';
import 'package:mangayomi/repositories/live_sync_journal_glitch.dart';
import 'package:mangayomi/services/live_sync/title_settings_glitch.dart';
import 'package:mangayomi/services/live_sync/app_settings_glitch.dart';
import 'package:mangayomi/services/live_sync/settings_glitch.dart';
import 'package:mangayomi/services/translate/page_translate_glitch.dart';
import 'package:mangayomi/services/upscale/upscale_glitch.dart';

class _Paths extends PathProviderPlatform {
  _Paths(this.path);
  final String path;
  @override
  Future<String?> getApplicationSupportPath() async => path;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'corrupt per-title OCR settings fall back and can be replaced',
    () async {
      final dir = Directory.systemTemp.createTempSync('corrupt-title-settings');
      final previous = PathProviderPlatform.instance;
      PathProviderPlatform.instance = _Paths(dir.path);
      addTearDown(() {
        PathProviderPlatform.instance = previous;
        dir.deleteSync(recursive: true);
      });
      final file = File('${dir.path}/$pageTranslateOverridesDirGlitch/1');
      await file.parent.create();
      for (final contents in ['{broken', '[]', '42']) {
        await file.writeAsString(contents);
        final container = ProviderContainer();
        try {
          final provider = pageTranslateOverrideProviderGlitch(1);
          expect(await container.read(provider.future), isNull);
          await container
              .read(provider.notifier)
              .set(const PageTranslateSettingGlitch(enabled: true));
          expect((await container.read(provider.future))?.enabled, isTrue);
          expect(jsonDecode(await file.readAsString())['enabled'], isTrue);
        } finally {
          container.dispose();
        }
      }
    },
  );

  test('per-title OCR persists, falls back, and sync matches identity rather than local ID', () async {
    final http = HttpOverrides.current;
    HttpOverrides.global = null;
    try {
      await Isar.initializeIsarCore(download: true);
    } finally {
      HttpOverrides.global = http;
    }
    final dir = Directory.systemTemp.createTempSync('title-settings');
    final previous = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _Paths(dir.path);
    final db = await Isar.open(
      [SourceSchema, MangaSchema, ChapterSchema, LiveSyncRecordGlitchSchema],
      directory: dir.path,
      name: 'titles',
    );
    final journal = LiveSyncJournalGlitch(db, 'test');
    var c = ProviderContainer();
    addTearDown(() async {
      c.dispose();
      await db.close();
      PathProviderPlatform.instance = previous;
      dir.deleteSync(recursive: true);
    });
    final source = Source(id: 9, lang: 'ja')
      ..sourceCodeLanguage = SourceCodeLanguage.javascript;
    db.writeTxnSync(() {
      db.sources.putSync(source);
      db.mangas.putAllSync([
        Manga(
          id: 1,
          source: 'Test',
          author: null,
          artist: null,
          genre: null,
          imageUrl: null,
          lang: 'ja',
          name: 'Title',
          status: Status.unknown,
          description: null,
          sourceId: 9,
          link: '/one',
        ),
        Manga(
          id: 2,
          source: 'Test',
          author: null,
          artist: null,
          genre: null,
          imageUrl: null,
          lang: 'ja',
          name: 'Title',
          status: Status.unknown,
          description: null,
          sourceId: 9,
          link: '/two',
        ),
      ]);
    });
    const global = PageTranslateSettingGlitch(
      enabled: true,
      source: 'ja',
      target: 'ko',
      ocr: 'assistant:nova',
    );
    const custom = PageTranslateSettingGlitch(
      enabled: false,
      source: 'en',
      target: 'ja',
      ocr: 'device:nova',
      translator: 'openai_compatible',
      compatible: true,
      consistencySummary: true,
    );
    await c.read(pageTranslateProviderGlitch.notifier).set(global);
    await c.read(pageTranslateOverrideProviderGlitch(1).notifier).set(custom);
    await c.read(pageTranslateOverrideProviderGlitch(2).future);
    expect(
      c.read(effectivePageTranslateProviderGlitch(1)).requireValue.toJson(),
      custom.toJson(),
    );
    expect(
      c.read(effectivePageTranslateProviderGlitch(2)).requireValue.toJson(),
      global.copyWith(enabled: false).toJson(),
    );
    await c
        .read(mangaUpscaleOverrideProviderGlitch(1).notifier)
        .set(MangaUpscaleModeGlitch.remote);
    final wire = await readTitleSettingsGlitch(journal);
    expect(wire.length, 3);
    expect(await readTitleSettingsGlitch(journal, groups: {}), isEmpty);
    final ocrOnly = await readTitleSettingsGlitch(
      journal,
      groups: {'title_ocr'},
    );
    expect(ocrOnly, hasLength(2));
    expect(ocrOnly.keys, contains(startsWith('title_ocr.')));
    final upscaleOnly = await readTitleSettingsGlitch(
      journal,
      groups: {'title_upscale'},
    );
    expect(upscaleOnly, hasLength(1));
    for (final entry in wire.entries) {
      expect(validLiveSyncSettingGlitch(entry.key, entry.value), isTrue);
      expect(
        liveSyncSettingKeysGlitch,
        contains(liveSyncSettingGroupGlitch(entry.key)),
      );
      expect(
        validLiveSyncSettingGlitch(entry.key, {
          ...entry.value,
          'url': '/other',
        }),
        isFalse,
      );
    }
    c.dispose();
    c = ProviderContainer();
    expect(
      (await c.read(pageTranslateOverrideProviderGlitch(1).future))!.toJson(),
      custom.toJson(),
    );
    db.writeTxnSync(() {
      db.mangas.deleteSync(1);
      db.mangas.putSync(
        Manga(
          id: 99,
          source: 'Test',
          author: null,
          artist: null,
          genre: null,
          imageUrl: null,
          lang: 'ja',
          name: 'Title',
          status: Status.unknown,
          description: null,
          sourceId: 9,
          link: '/one',
        ),
      );
    });
    await c
        .read(mangaUpscaleOverrideProviderGlitch(99).notifier)
        .set(MangaUpscaleModeGlitch.waifu2x);
    final legacy = wire.entries.singleWhere(
      (e) => e.key.startsWith('title_ocr.'),
    );
    final legacyWire = {
      ...wire,
      legacy.key.replaceFirst('title_ocr.', 'title_upscale.'): {
        ...legacy.value,
        'value': 'off',
      },
    };
    final apply = FutureProvider<void>(
      (ref) => applyTitleSettingsGlitch(ref, journal, legacyWire),
    );
    await c.read(apply.future);
    expect(
      (await c.read(pageTranslateOverrideProviderGlitch(99).future))!
          .toFileJson(),
      custom.toFileJson(),
    );
    expect(
      await c.read(mangaUpscaleOverrideProviderGlitch(99).future),
      MangaUpscaleModeGlitch.off,
    );
    expect(await c.read(pageTranslateOverrideProviderGlitch(2).future), isNull);
    final oldClient = FutureProvider<void>(
      (ref) => applyTitleSettingsGlitch(ref, journal, {
        legacy.key: {
          ...legacy.value,
          'value': custom.copyWith(target: 'en').toJson(),
        },
      }),
    );
    await c.read(oldClient.future);
    expect(
      (await c.read(pageTranslateOverrideProviderGlitch(99).future))!
          .toFileJson(),
      custom.copyWith(target: 'en').toFileJson(),
    );
    await c.read(pageTranslateOverrideProviderGlitch(99).notifier).set(null);
    await c.read(mangaUpscaleOverrideProviderGlitch(99).notifier).set(null);
    await c.read(pageTranslateProviderGlitch.future);
    final reset = await readTitleSettingsGlitch(journal);
    expect(reset.values.every((v) => v['value'] == null), isTrue);
    await c.read(pageTranslateOverrideProviderGlitch(99).notifier).set(custom);
    await c
        .read(mangaUpscaleOverrideProviderGlitch(99).notifier)
        .set(MangaUpscaleModeGlitch.remote);
    final applyReset = FutureProvider<void>(
      (ref) => applyTitleSettingsGlitch(ref, journal, reset),
    );
    await c.read(applyReset.future);
    expect(
      await c.read(pageTranslateOverrideProviderGlitch(99).future),
      isNull,
    );
    expect(await c.read(mangaUpscaleOverrideProviderGlitch(99).future), isNull);
    expect(
      c.read(effectivePageTranslateProviderGlitch(99)).requireValue.toJson(),
      global.copyWith(enabled: false).toJson(),
    );
    expect(
      jsonDecode(
        File('${dir.path}/$pageTranslateOverridesDirGlitch/99')
            .readAsStringSync(),
      ),
      isNull,
    );
    await c.read(pageTranslateOverrideProviderGlitch(777).notifier).set(custom);
    await c
        .read(mangaUpscaleOverrideProviderGlitch(777).notifier)
        .set(MangaUpscaleModeGlitch.remote);
    expect(await cleanTitleSettingsGlitch({1, 2, 99}), 1);
    expect(
      File('${dir.path}/$pageTranslateOverridesDirGlitch/777').existsSync(),
      isFalse,
    );
    expect(
      File('${dir.path}/glitch_manga_upscale_overrides/777').existsSync(),
      isFalse,
    );
    expect(
      File('${dir.path}/$pageTranslateOverridesDirGlitch/99').existsSync(),
      isTrue,
    );
    db.writeTxnSync(() => db.mangas.liveGlitch.deleteSync(99));
    await wipeTitleSettingsGlitch(99);
    expect(
      File('${dir.path}/$pageTranslateOverridesDirGlitch/99').existsSync(),
      isFalse,
    );
    expect(
      File('${dir.path}/glitch_manga_upscale_overrides/99').existsSync(),
      isFalse,
    );
  });
}
