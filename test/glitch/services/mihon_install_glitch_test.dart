import 'dart:convert';
import 'dart:io';
import 'dart:ffi';

import 'package:crypto/crypto.dart';
import 'package:ffi/ffi.dart';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/eval/mihon/service.dart';
import 'package:mangayomi/eval/model/filter.dart';
import 'package:mangayomi/eval/model/source_preference.dart';
import 'package:mangayomi/glitch/eval/mihon/runtime_glitch.dart';
import 'package:mangayomi/glitch/eval/mihon/failure_glitch.dart';
import 'package:mangayomi/glitch/eval/mihon/source_glitch.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/repositories/db.dart';
import 'package:mangayomi/repositories/db_write_queue.dart';
import 'package:mangayomi/repositories/source_repository.dart';
import 'package:mangayomi/services/fetch_sources_list.dart';

void main() {
  test(
    'a failed load or metadata call never commits an installation',
    () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final saved = HttpOverrides.current;
      HttpOverrides.global = null;
      final dir = Directory.systemTemp.createTempSync('mihon-test');
      const channel = MethodChannel('plugins.flutter.io/path_provider');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (_) async => dir.path);
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      await Isar.initializeIsarCore(download: false);
      isar = await Isar.open(
        [
          ChapterSchema,
          MangaSchema,
          SourceSchema,
          SourcePreferenceSchema,
          SourcePreferenceStringValueSchema,
          SettingsSchema,
        ],
        directory: dir.path,
        name: 'mangayomiDb',
      );
      final site = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() async {
        await site.close(force: true);
        await dbWriteQueue.run(() async {});
        await isar.close(deleteFromDisk: true);
        dir.deleteSync(recursive: true);
        HttpOverrides.global = saved;
      });
      final dylib = Platform.environment['MIHON_TEST_LIBRARY'];
      if (dylib != null) {
        final ptr = dylib.toNativeUtf8();
        final load = DynamicLibrary.process()
            .lookupFunction<
              Pointer<Void> Function(Pointer<Utf8>, Int32),
              Pointer<Void> Function(Pointer<Utf8>, int)
            >('dlopen');
        expect(load(ptr, 10), isNot(nullptr));
        malloc.free(ptr);
      }
      final server = 'http://127.0.0.1:${site.port}';
      const id = '9223372036854775807';
      final listing = Source(
        id: 'mihon-$id'.hashCode,
        sourceCodeUrl: '$server/test.apk',
        lang: 'ko',
        version: '2',
        baseUrl: 'https://same.test',
      )..sourceCodeLanguage = SourceCodeLanguage.mihon;
      preserveMihonIdGlitch(listing, id);
      var bytes = <int>[1, 2, 3];
      site.listen((req) async {
        expect(req.uri.path, '/test.apk');
        req.response.add(bytes);
        await req.response.close();
      });
      Future<void> install() => updateSource(listing, null, ItemType.manga);
      await expectLater(install(), throwsFormatException);
      expect(sourceRepository.getById(listing.id!), isNull);
      final old = Source.fromJson(listing.toJson())
        ..version = '1'
        ..isAdded = true
        ..sourceCode = 'AA=='
        ..preferenceList = '[{"key":"keep"}]';
      await sourceRepository.save(old);
      await expectLater(install(), throwsFormatException);
      expect(sourceRepository.getById(listing.id!)!.toJson(), old.toJson());
      final path = Platform.environment['MIHON_TEST_APK'];
      if (path == null) return;
      bytes = File(path).readAsBytesSync();
      preserveMihonIdGlitch(listing, '17');
      await expectLater(
        install(),
        throwsA(
          isA<MihonFailureGlitch>().having(
            (e) => e.kind,
            'kind',
            MihonFailureKindGlitch.selection,
          ),
        ),
      );
      expect(sourceRepository.getById(listing.id!)!.sourceCode, old.sourceCode);
      preserveMihonIdGlitch(listing, id);
      await install();
      final updated = sourceRepository.getById(listing.id!)!;
      expect(updated.version, '2');
      expect(updated.sourceCode, base64Encode(bytes));
      expect(updated.supportLatest, true);
      expect(mihonIdGlitch(updated), id);
      final service = MihonExtensionService(updated);
      addTearDown(service.dispose);
      expect((await service.getPopular(1)).list.single.name, 'second/1/1');
      expect(
        (await service.getLatestUpdates(1)).list.single.name,
        'second/new/1',
      );
      expect(
        (await service.search('test', 1, [])).list.single.name,
        'second/test',
      );
      final detail = await service.getDetail('/story');
      expect(detail.name, 'second/story');
      expect(detail.chapters!.single.url, '/story/1');
      expect(
        (await service.getPageList('/story/1')).single.url,
        'https://fixture.invalid/story/1.png',
      );
      await expectLater(
        service.search('error', 1, []),
        throwsA(
          isA<MihonFailureGlitch>().having(
            (e) => e.kind,
            'kind',
            MihonFailureKindGlitch.extension,
          ),
        ),
      );
      final both = await Future.wait([
        service.getPopular(1),
        service.getPopular(1),
      ]);
      expect(
        both.map((v) => v.list.single.name),
        unorderedEquals(['second/1/2', 'second/1/3']),
      );
      final first = Source.fromJson(updated.toJson());
      preserveMihonIdGlitch(first, '1');
      expect(
        (await MihonExtensionService(first).getPopular(1)).list.single.name,
        'first/1/1',
      );
      final cases = Platform.environment['MIHON_RELEASE_CASES'];
      if (cases == null) return;
      final releases = Platform.environment['MIHON_RELEASE_DIR']!;
      for (final row in jsonDecode(File(cases).readAsStringSync()) as List) {
        bytes = File('$releases/${row["file"]}').readAsBytesSync();
        expect(sha256.convert(bytes).toString(), row['sha256']);
        final kind = row['kind'] == 'Anime' ? ItemType.anime : ItemType.manga;
        for (final id in row['ids'] as List) {
          final release = Source(
            id: 'mihon-$id'.hashCode,
            sourceCodeUrl: '$server/test.apk',
            baseUrl: row['baseUrl'] ?? '',
            version: '1',
            lang: 'en',
            itemType: kind,
          )..sourceCodeLanguage = SourceCodeLanguage.mihon;
          preserveMihonIdGlitch(release, id);
          await updateSource(release, null, kind);
          final stored = sourceRepository.getById(release.id!)!;
          expect(mihonIdGlitch(stored), id);
          expect(stored.supportLatest, row['metadata']['supportLatest']);
          if (row['installOnly'] == true) continue;
          if (row['file'] == 'aniyomi-en.animetake-v16.24.apk') {
            final browser = MihonExtensionService(stored);
            addTearDown(browser.dispose);
            final filters = browser.getFilterList().filters;
            final letters = filters.whereType<GroupFilter>().singleWhere(
              (group) => group.name == 'Letter',
            );
            expect(letters.state, hasLength(26));
            expect(browser.getSourcePreferences(), hasLength(2));
            final first = letters.state.first as CheckBoxFilter;
            expect(first.name, 'A');
            first.state = true;
            if (Platform.environment['MIHON_LIVE'] == '1') {
              stored.baseUrl = 'https://animetake.tv';
              final result = await browser.search('', 1, filters);
              expect(result.list, isNotEmpty);
              expect(result.list.first.name, startsWith('A'));
            }
          }
          if (id != row['ids'][0] || kind != ItemType.manga) continue;
          if (row['file'] == 'tachiyomi-all.commitstrip-v1.6.1.apk') {
            await verifyOutsideListing(stored);
          }
          final reader = MihonExtensionService(stored);
          addTearDown(reader.dispose);
          expect((await reader.search('test', 1, [])).list, isEmpty);
          if (row['popular'] != null ||
              (row['thumbnail'] != null &&
                  Platform.environment['MIHON_LIVE'] == '1')) {
            final list = (await reader.getPopular(1)).list;
            expect(list, isNotEmpty);
            if (row['thumbnail'] != null) {
              final data = Uri.parse(list.first.imageUrl!).data!;
              expect(data.mimeType, 'image/png');
              expect(
                sha256.convert(data.contentAsBytes()).toString(),
                row['thumbnail'],
              );
            }
          }
        }
      }
    },
  );
}

Future<void> verifyOutsideListing(Source source) async {
  const url = 'https://www.commitstrip.com/en/1999';
  Manga book(int id, String title) => Manga(
    source: source.name,
    sourceId: id,
    lang: source.lang,
    author: null,
    artist: null,
    genre: null,
    imageUrl: null,
    link: url,
    name: title,
    status: Status.ongoing,
    description: null,
    favorite: true,
    lastRead: 1234,
  );
  final id = source.id!;
  final saved = book(id, 'Saved title');
  final mangaId = isar.writeTxnSync(() {
    isar.mangas.putSync(book(id + 1, 'Other source'));
    return isar.mangas.putSync(saved);
  });
  final chapterId = isar.writeTxnSync(
    () => isar.chapters.putSync(
      Chapter(
        mangaId: mangaId,
        name: 'Saved chapter',
        lastPageRead: '17',
        isRead: true,
        isBookmarked: true,
      ),
    ),
  );
  void unchanged() {
    final original = isar.mangas.getSync(mangaId)!;
    expect(original.name, 'Saved title');
    expect(original.lastRead, 1234);
    final progress = isar.chapters.getSync(chapterId)!;
    expect(progress.lastPageRead, '17');
    expect(progress.isRead, isTrue);
    expect(progress.isBookmarked, isTrue);
  }

  final runtime = MihonRuntimeGlitch();
  addTearDown(runtime.dispose);
  Future<dynamic> details() => runtime.call(source, {
    'method': 'getDetailsManga',
    'mangaData': {'url': url},
  });
  expect(storedMihonTitleGlitch(source, '$url/'), isNull);
  expect((await details())['title'], 'Saved title');
  unchanged();
  final reader = MihonExtensionService(source);
  addTearDown(reader.dispose);
  await expectLater(reader.getDetail(url), throwsA(isA<MihonFailureGlitch>()));
  unchanged();
  isar.writeTxnSync(() => isar.mangas.putSync(book(id, 'Ambiguous title')));
  expect(storedMihonTitleGlitch(source, url), isNull);
  await expectLater(details(), throwsA(isA<MihonFailureGlitch>()));
  unchanged();
}
