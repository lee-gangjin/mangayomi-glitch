import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/eval/javascript/service.dart';
import 'package:mangayomi/eval/lib.dart';
import 'package:mangayomi/eval/model/source_preference.dart';
import 'package:mangayomi/glitch/services/source_read_progress_glitch.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/download.dart';
import 'package:mangayomi/models/history.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/models/update.dart';
import 'package:mangayomi/modules/manga/reader/providers/reader_controller_provider.dart';
import 'package:mangayomi/repositories/chapter_repository.dart';
import 'package:mangayomi/repositories/db.dart';
import 'package:mangayomi/repositories/db_write_queue.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:mangayomi/services/get_detail.dart';
import 'package:mangayomi/services/isolate_service.dart';
import 'package:mangayomi/services/update_manga_detail_providers.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

class _Paths extends PathProviderPlatform {
  _Paths(this.path);
  final String path;
  @override
  Future<String?> getApplicationDocumentsPath() async => path;
}

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  final ports = Platform.environment['READ_PROGRESS_TEST_PORTS'];
  final script = Platform.environment['READ_PROGRESS_TEST_SOURCE'];
  for (final port in (ports ?? '25620').split(',').map(int.parse)) {
    test(
      'Komga isolated server $port through the JS host, reader and DB',
      () async {
        expect([25620, 25621, 25622], contains(port));
        binding.defaultBinaryMessenger.setMockMethodCallHandler(
          const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
          (_) async => throw StateError('Native keychain forbidden'),
        );
        HttpOverrides.global = null;
        await Isar.initializeIsarCore(download: true);
        final directory = Directory.systemTemp.createTempSync(
          'komga-app-integration-',
        );
        final paths = PathProviderPlatform.instance;
        PathProviderPlatform.instance = _Paths(directory.path);
        final client = HttpClient();
        final proxy = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        final requests = <Map<String, dynamic>>[];
        proxy.listen((incoming) async {
          final body = await incoming.fold<List<int>>(
            [],
            (a, b) => a..addAll(b),
          );
          final request = await client.openUrl(
            incoming.method,
            Uri.parse('http://127.0.0.1:$port${incoming.uri}'),
          );
          incoming.headers.forEach((key, values) {
            if (key != 'host' && key != 'content-length') {
              request.headers.set(key, values);
            }
          });
          request.add(body);
          final response = await request.close();
          incoming.response.statusCode = response.statusCode;
          response.headers.forEach((key, values) {
            if (key != 'transfer-encoding' && key != 'content-length') {
              incoming.response.headers.set(key, values);
            }
          });
          requests.add({
            'method': incoming.method,
            'path': incoming.uri.path,
            'status': response.statusCode,
            'body': utf8.decode(body),
          });
          await response.pipe(incoming.response);
        });
        final prefs = {
          'server_url': 'http://127.0.0.1:${proxy.port}',
          'username': 'test@example.com',
          'password': 'testpass123',
        };
        final source =
            Source(id: 1103402871, name: 'Komga', lang: 'ko', isAdded: true)
              ..sourceCodeLanguage = SourceCodeLanguage.javascript
              ..sourceCode = File(script!).readAsStringSync();
        isar = await Isar.open(
          [
            ChapterSchema,
            MangaSchema,
            SettingsSchema,
            SourceSchema,
            SourcePreferenceSchema,
            SourcePreferenceStringValueSchema,
            DownloadSchema,
            HistorySchema,
            UpdateSchema,
          ],
          directory: directory.path,
          name: 'komga_app',
        );
        isar.writeTxnSync(() {
          isar.settings.putSync(Settings(defaultReaderMode: ReaderMode.ltr));
          isar.sources.putSync(source);
          for (final entry in prefs.entries) {
            isar.sourcePreferences.putSync(
              SourcePreference(
                sourceId: source.id,
                key: entry.key,
                editTextPreference: EditTextPreference(value: entry.value),
              ),
            );
          }
        });
        final service = JsExtensionService(source);
        final originalSend = sourceReadSendGlitch;
        final originalSupports = sourceReadSupportsGlitch;
        sourceReadSupportsGlitch = (source) async =>
            await glitchHandleWorkerRequest({
              'serviceType': 'supportsReadProgressGlitch',
              'source': source,
            }) as bool;
        sourceReadSendGlitch = (source, url, payload) async =>
            await glitchHandleWorkerRequest({
              'serviceType': 'setReadProgressGlitch',
              'source': source,
              'url': url,
              'query': payload,
            }) as bool;
        final container = ProviderContainer(
          overrides: [
            getDetailProvider.overrideWith(
              (ref, args) => service.getDetail(args.url),
            ),
          ],
        );
        addTearDown(() async {
          container.dispose();
          await dbWriteQueue.run(() {});
          sourceReadSendGlitch = originalSend;
          sourceReadSupportsGlitch = originalSupports;
          service.dispose();
          invalidateExtensionPreferencesGlitch({source.id!});
          settingsRepository.forget();
          await isar.close(deleteFromDisk: true);
          await proxy.close(force: true);
          client.close(force: true);
          PathProviderPlatform.instance = paths;
          directory.deleteSync(recursive: true);
        });
        Future<dynamic> backend(
          String method,
          String path, [
          Object? body,
        ]) async {
          final request = await client.openUrl(
            method,
            Uri.parse('http://127.0.0.1:$port$path'),
          );
          request.headers.set(
            'Authorization',
            'Basic ${base64Encode(utf8.encode('test@example.com:testpass123'))}',
          );
          if (body != null) {
            request.headers.contentType = ContentType.json;
            request.write(jsonEncode(body));
          }
          final response = await request.close();
          expect(response.statusCode, lessThan(300));
          final text = await utf8.decoder.bind(response).join();
          return text.isEmpty ? null : jsonDecode(text);
        }

        final series = (await service.getPopular(1)).list.first;
        final detail = await service.getDetail(series.link!);
        for (final chapter in detail.chapters!) {
          await backend('DELETE', '${chapter.url}/read-progress');
        }
        isar.writeTxnSync(
          () => isar.mangas.putSync(
            Manga(
              id: 1,
              sourceId: source.id,
              source: 'Komga',
              lang: 'ko',
              link: series.link,
              name: detail.name,
              author: '',
              artist: '',
              genre: [],
              imageUrl: '',
              status: Status.ongoing,
              description: '',
            ),
          ),
        );
        Future<void> refresh() async => container.refresh(
          updateMangaDetailProvider(
            mangaId: 1,
            isInit: false,
            showToast: false,
          ).future,
        );
        await refresh();
        var chapter = chapterRepository.getAllByMangaId(1).first;
        final url = chapter.url!;
        Future<void> flush() =>
            sourceReadQueueGlitch.flush('${isar.directory}/1/${chapter.id}');
        int writes() => requests
            .where((r) => r['method'] == 'PATCH' || r['method'] == 'DELETE')
            .length;
        final pages = await service.getPageList(url);
        expect(pages, hasLength(5));
        expect(writes(), 0);
        final readerProvider = readerControllerProvider(chapter: chapter);
        container.read(readerProvider);
        final reader = container.read(readerProvider.notifier);
        for (final index in [0, 1, 2]) {
          reader.setPageIndex(index, false, pages);
          await reader.sourceReadSessionGlitch.shown(
            reader.chapter,
            () => reader.setPageIndex(index, true, pages),
          );
          await dbWriteQueue.run(() {});
        }
        expect(writes(), 0);
        await Future<void>.delayed(const Duration(milliseconds: 2200));
        await flush();
        expect(writes(), 1);
        expect((await backend('GET', url))['readProgress']['page'], 3);
        expect(chapterRepository.getById(chapter.id!).lastPageRead, '3');
        reader.setPageIndex(1, true, pages);
        await reader.sourceReadSessionGlitch.close();
        await dbWriteQueue.run(() {});
        expect(
          chapterRepository.getById(chapter.id!).lastPageRead,
          '2',
          reason: 'final reader save committed',
        );
        await flush();
        expect(
          writes(),
          2,
          reason:
              'final send after DB save: ${chapterRepository.getById(chapter.id!).toJson()}',
        );
        expect((await backend('GET', url))['readProgress']['page'], 2);
        reader.keepAliveLink?.close();

        chapter = chapterRepository.getById(chapter.id!)..isRead = true;
        await chapterRepository.putReadGlitch([chapter]);
        await flush();
        expect((await backend('GET', url))['readProgress']['completed'], true);
        final completedProvider = readerControllerProvider(chapter: chapter);
        container.read(completedProvider);
        final rereader = container.read(completedProvider.notifier);
        rereader.setPageIndex(1, true, pages);
        await rereader.sourceReadSessionGlitch.close();
        await dbWriteQueue.run(() {});
        await flush();
        expect((await backend('GET', url))['readProgress']['completed'], true);
        rereader.keepAliveLink?.close();
        expect(
          requests.where((r) => r['method'] == 'PATCH').last['body'],
          '{"completed":true}',
        );
        chapter = chapterRepository.getById(chapter.id!)..isRead = false;
        await chapterRepository.putReadGlitch([chapter]);
        await flush();
        expect((await backend('GET', url))['readProgress'], isNull);
        expect(requests.last['method'], 'DELETE');
        final beforeReceive = writes();
        await Future<void>.delayed(const Duration(milliseconds: 1100));
        await backend('PATCH', '$url/read-progress', {'page': 4});
        await refresh();
        chapter = chapterRepository.getById(chapter.id!);
        expect(chapter.lastPageRead, '4');
        expect(chapter.isRead, false);
        expect(chapter.readUpdatedAtGlitch! % 1000, 0);
        final receivedAt = chapter.readUpdatedAtGlitch;
        await refresh();
        expect(
          chapterRepository.getById(chapter.id!).readUpdatedAtGlitch,
          receivedAt,
        );
        await backend('DELETE', '$url/read-progress');
        final absent = (await service.getDetail(series.link!)).chapters!
            .firstWhere((c) => c.url == url);
        expect(
          [absent.isRead, absent.lastPageRead, absent.readAt],
          [null, null, null],
        );
        await refresh();
        expect(chapterRepository.getById(chapter.id!).lastPageRead, '4');
        await flush();
        expect(writes(), beforeReceive);
        final legacyPath =
            Platform.environment['READ_PROGRESS_TEST_LEGACY_SOURCE'];
        if (legacyPath != null) {
          final legacy = JsExtensionService(
            Source.fromJson(source.toJson())
              ..sourceCode = File(legacyPath).readAsStringSync(),
          );
          try {
            expect(
              await legacy.setReadProgressGlitch(url, {
                'read': true,
                'page': 0,
                'pages': 0,
              }),
              false,
            );
            expect(
              (await legacy.getDetail(series.link!)).chapters,
              hasLength(3),
            );
            expect(await legacy.getPageList(url), hasLength(5));
            expect(writes(), beforeReceive);
          } finally {
            legacy.dispose();
          }
        }
        final output = Platform.environment['READ_PROGRESS_TEST_OUTPUT'];
        if (output != null) {
          File('$output/$port.json').writeAsStringSync(
            jsonEncode({
              'port': port,
              'writes': beforeReceive,
              'requests': requests,
              'receivedAt': receivedAt,
              'localPageAfterRemoteDelete': '4',
            }),
          );
        }
      },
      skip: ports == null || script == null,
      timeout: const Timeout(Duration(minutes: 2)),
    );
  }
}
