import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/eval/model/m_chapter.dart';
import 'package:mangayomi/eval/model/source_preference.dart';
import 'package:mangayomi/glitch/models/source_read_progress_glitch.dart';
import 'package:mangayomi/glitch/repositories/live_sync_journal_glitch.dart';
import 'package:mangayomi/glitch/services/source_read_progress_glitch.dart';
import 'package:mangayomi/glitch/services/reader/manga_resume_glitch.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/modules/manga/reader/providers/reader_controller_provider.dart';
import 'package:mangayomi/repositories/chapter_repository.dart';
import 'package:mangayomi/repositories/db.dart';
import 'package:mangayomi/repositories/db_write_queue.dart';
import 'package:mangayomi/repositories/settings_repository.dart';

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  late Chapter chapter;
  late List<Map<String, dynamic>> sent;
  final originalSend = sourceReadSendGlitch;
  final originalSupports = sourceReadSupportsGlitch;
  Future<void> flush() => sourceReadQueueGlitch.flush('${isar.directory}/1/1');
  setUpAll(() async {
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
      (_) async => throw StateError(
        'Native keychain access is forbidden in this harness',
      ),
    );
    await Isar.initializeIsarCore(download: true);
  });
  setUp(() async {
    directory = Directory.systemTemp.createTempSync('source-read-glitch-');
    isar = await Isar.open(
      [
        ChapterSchema,
        MangaSchema,
        SettingsSchema,
        SourceSchema,
        SourcePreferenceSchema,
      ],
      directory: directory.path,
      name: 'source_read',
    );
    chapter = Chapter(
      id: 1,
      mangaId: 1,
      name: '1',
      url: '/book/1',
      lastPageRead: '2',
      updatedAt: 100,
      readUpdatedAtGlitch: 100,
    );
    isar.writeTxnSync(() {
      isar.settings.putSync(Settings());
      isar.sources.putSync(
        Source(id: 1, name: 'Example', isAdded: true)
          ..sourceCodeLanguage = SourceCodeLanguage.javascript,
      );
      isar.mangas.putSync(
        Manga(
          id: 1,
          sourceId: 1,
          source: 'Example',
          author: '',
          artist: '',
          genre: [],
          imageUrl: '',
          lang: 'en',
          link: '/series',
          name: 'Example',
          status: Status.ongoing,
          description: '',
        ),
      );
      isar.chapters.putSync(chapter);
      chapter.manga.value = isar.mangas.getSync(1);
      chapter.manga.saveSync();
    });
    sent = [];
    sourceReadSendGlitch = (source, url, payload) async {
      sent.add(jsonDecode(payload)['progress'] as Map<String, dynamic>);
      return true;
    };
  });
  tearDown(() async {
    await flush();
    await dbWriteQueue.run(() {});
    settingsRepository.forget();
    await isar.close(deleteFromDisk: true);
    directory.deleteSync(recursive: true);
    sourceReadSendGlitch = originalSend;
    sourceReadSupportsGlitch = originalSupports;
  });

  for (final mode in ['sync', 'async', 'sync batch', 'async batch']) {
    test(
      'nullable chapter IDs preserve auto-increment in $mode writes',
      () async {
        final restored = Chapter(
          id: null,
          mangaId: 1,
          name: 'Restored chapter',
          lastPageRead: '4',
          updatedAt: 200,
        );
        switch (mode) {
          case 'sync':
            isar.writeTxnSync(() => isar.chapters.liveGlitch.putSync(restored));
          case 'async':
            await isar.writeTxn(() => isar.chapters.liveGlitch.put(restored));
          case 'sync batch':
            isar.writeTxnSync(
              () => isar.chapters.liveGlitch.putAllSync([restored]),
            );
          case 'async batch':
            await isar.writeTxn(
              () => isar.chapters.liveGlitch.putAll([restored]),
            );
        }
        expect(restored.id, isNotNull);
        final stored = isar.chapters.getSync(restored.id!)!;
        expect(stored.lastPageRead, '4');
        expect(stored.readUpdatedAtGlitch, 200);
        expect(sent, isEmpty);
      },
    );
  }

  test(
    'queue sends newest once on close and skips duplicate DB saves',
    () async {
      for (var page = 2; page <= 5; page++) {
        chapter.lastPageRead = '$page';
        chapter.updatedAt = 100 + page;
        await chapterRepository.putAll([chapter]);
        sendSourceReadProgressGlitch(chapter, page: page, pages: 10);
      }
      expect(sent, isEmpty);
      await flush();
      expect(sent, [
        {'read': false, 'page': 5, 'pages': 10},
      ]);
      await chapterRepository.save(chapter);
      sendSourceReadProgressGlitch(chapter, page: 5, pages: 10);
      await flush();
      expect(sent, hasLength(1));
    },
  );

  test(
    'manual completion and reset use unknown positions and preserve DB resume',
    () async {
      chapter.isRead = true;
      await chapterRepository.putReadGlitch([chapter]);
      await flush();
      expect(sent.last, {'read': true, 'page': 0, 'pages': 0});
      chapter.isRead = false;
      await chapterRepository.putReadGlitch([chapter]);
      await flush();
      expect(sent.last, {'read': false, 'page': 0, 'pages': 0, 'reset': true});
      expect(
        mangaResumePageGlitch(isar.chapters.getSync(1)!, incognito: false),
        0,
      );
    },
  );

  test(
    'newer incoming state invalidates pending send without an echo',
    () async {
      sendSourceReadProgressGlitch(chapter, page: 2, pages: 10);
      applySourceReadProgressGlitch(
        chapter,
        MChapter(isRead: false, lastPageRead: '7', readAt: '200'),
      );
      await chapterRepository.putAll([chapter]);
      await flush();
      expect(sent, isEmpty);
      expect(mangaResumePageGlitch(chapter, incognito: false), 6);
      final stored = isar.chapters.getSync(1)!;
      stored.name = 'metadata';
      stored.updatedAt = 500;
      await chapterRepository.putAll([stored]);
      expect(isar.chapters.getSync(1)!.readUpdatedAtGlitch, 200);
    },
  );

  test('incognito and changing source account discard queued work', () async {
    sendSourceReadProgressGlitch(chapter, page: 2, pages: 10);
    await settingsRepository.update((s) => s.incognitoMode = true);
    await flush();
    expect(sent, isEmpty);
    await settingsRepository.update((s) => s.incognitoMode = false);
    sendSourceReadProgressGlitch(chapter, page: 2, pages: 10);
    isar.writeTxnSync(
      () => isar.sources.putSync(
        isar.sources.getSync(1)!..preferenceList = 'changed account',
      ),
    );
    await flush();
    expect(sent, isEmpty);
  });

  test('failure is isolated and retries only on a fresh save', () async {
    var attempts = 0;
    sourceReadSendGlitch = (source, url, payload) async {
      attempts++;
      if (attempts == 1) throw StateError('offline');
      return true;
    };
    sendSourceReadProgressGlitch(chapter, page: 2, pages: 10);
    await flush();
    await flush();
    expect(attempts, 1);
    sendSourceReadProgressGlitch(chapter, page: 2, pages: 10);
    await flush();
    expect(attempts, 2);
  });

  test(
    'shown pages persist only for supporting sources, without LiveSync',
    () async {
      for (final supported in [false, true]) {
        var probes = 0, saves = 0;
        sourceReadSupportsGlitch = (_) async {
          probes++;
          return supported;
        };
        final session = SourceReaderSessionGlitch();
        await session.shown(chapter, () => saves++);
        await session.shown(chapter, () => saves++);
        expect(probes, 1);
        expect(saves, supported ? 2 : 0);
        await session.close();
      }
    },
  );

  test(
    'received jumps and completion never echo through saves or close',
    () async {
      final session = SourceReaderSessionGlitch();
      final pending = Completer<void>();
      session.saved(pending.future, chapter, 2, 10, []);
      session.received(page: 5, displayedPage: 4);
      pending.complete();
      await pending.future;
      session.saved(Future.value(), chapter, 5, 10, []);
      session.saved(Future.value(), chapter, 4, 10, []);
      await session.close();
      expect(sent, isEmpty);
      final finished = SourceReaderSessionGlitch()..received(complete: true);
      finished.saved(Future.value(), chapter, 5, 10, []);
      await finished.close();
      expect(sent, isEmpty);
    },
  );

  test(
    'a reader already open when completion arrives keeps read true',
    () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final provider = readerControllerProvider(chapter: chapter);
      container.read(provider);
      final reader = container.read(provider.notifier);
      final received = chapterRepository.getById(1);
      applySourceReadProgressGlitch(
        received,
        MChapter(isRead: true, lastPageRead: '10', readAt: '200'),
      );
      await chapterRepository.putAll([received]);
      reader.setPageIndex(2, true, List.filled(10, 'page'));
      await reader.sourceReadSessionGlitch.close();
      expect(chapterRepository.getById(1).isRead, true);
      expect(
        chapterRepository.getById(1).readUpdatedAtGlitch,
        greaterThan(200),
      );
      expect(sent.single['read'], true);
    },
  );

  test(
    'effective preferences changed by another sync invalidate pending work',
    () async {
      isar.writeTxnSync(
        () => isar.sourcePreferences.putSync(
          SourcePreference(
            id: 1,
            sourceId: 1,
            key: 'account',
            editTextPreference: EditTextPreference(value: 'first'),
          ),
        ),
      );
      sendSourceReadProgressGlitch(chapter, page: 2, pages: 10);
      isar.writeTxnSync(
        () => isar.sourcePreferences.putSync(
          SourcePreference(
            id: 1,
            sourceId: 1,
            key: 'account',
            editTextPreference: EditTextPreference(value: 'second'),
          ),
        ),
      );
      await flush();
      expect(sent, isEmpty);
    },
  );

  test(
    'close before the DB save finishes sends after the commit only',
    () async {
      final gate = Completer<void>();
      final session = SourceReaderSessionGlitch();
      session.saved(gate.future, chapter, 2, 10, []);
      session.close();
      expect(sent, isEmpty);
      gate.complete();
      await gate.future;
      await flush();
      expect(sent, hasLength(1));
    },
  );

  test(
    'async and sync DB writes distinguish read and metadata stamps',
    () async {
      final changed = Chapter.fromJson(chapter.toJson())
        ..lastPageRead = '3'
        ..updatedAt = 300;
      await isar.writeTxn(() => isar.chapters.liveGlitch.put(changed));
      expect(isar.chapters.getSync(1)!.readUpdatedAtGlitch, 300);
      final meta = isar.chapters.getSync(1)!
        ..name = 'new'
        ..updatedAt = 500;
      isar.writeTxnSync(() => isar.chapters.liveGlitch.putAllSync([meta]));
      expect(isar.chapters.getSync(1)!.readUpdatedAtGlitch, 300);
    },
  );

  test(
    'running writes stay ordered and only the newest waiting value follows',
    () async {
      final queue = SourceReadQueueGlitch(
        delay: const Duration(milliseconds: 10),
      );
      final gate = Completer<void>();
      final calls = <int>[];
      queue.add('chapter', () async {
        calls.add(1);
        await gate.future;
        return true;
      }, immediate: true);
      queue.add('chapter', () async {
        calls.add(2);
        return true;
      });
      queue.add('chapter', () async {
        calls.add(3);
        return true;
      });
      final finished = queue.flush('chapter');
      expect(calls, [1]);
      gate.complete();
      await finished;
      expect(calls, [1, 3]);
    },
  );
}
