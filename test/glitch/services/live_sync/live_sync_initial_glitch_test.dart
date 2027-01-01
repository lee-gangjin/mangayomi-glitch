import 'package:flutter/foundation.dart';
import 'package:mangayomi/services/live_sync/database_glitch.dart';
import 'package:mangayomi/services/live_sync/worker_glitch.dart';
import 'package:mangayomi/repositories/live_sync_journal_glitch.dart';
import 'package:mangayomi/services/live_sync/outbox_glitch.dart';
import 'package:mangayomi/providers/chapter_number_notice_glitch.dart';
import 'package:mangayomi/providers/detail_visibility.dart';

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'package:mangayomi/services/http/sni_fragment_glitch.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/main.dart' as app;
import 'package:mangayomi/models/category.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/download.dart';
import 'package:mangayomi/models/history.dart';
import 'package:mangayomi/models/live_sync_record_glitch.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/models/update.dart';
import 'package:mangayomi/models/sync_chapter_alias_glitch.dart';
import 'package:mangayomi/services/live_sync/account_glitch.dart';
import 'package:mangayomi/services/extension_reading_glitch.dart';
import 'package:mangayomi/services/live_sync/runtime_glitch.dart';
import 'package:mangayomi/services/live_sync/settings_glitch.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:mangayomi/providers/general_state_provider.dart';
import 'package:mangayomi/providers/browse_state_provider.dart';

class _MeasuredClient extends http.BaseClient {
  final inner = IOClient(HttpClient()..autoUncompress = false);
  int sentBytes = 0, receivedBytes = 0;
  bool interruptPage = false, blocked = false;
  String? pageCursor, snapshotPage;
  bool interruptSnapshot = false;
  final pullFeatures = <String>[];
  final firstPullChapters = <String>{};
  final firstSnapshotChapters = <String>{};
  final counts = <String, int>{};
  final requestMicros = <String, int>{};
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final path = request.url.path.split('/').last;
    if (blocked) throw const SocketException('synthetic page interruption');
    if (path == 'pull') {
      pullFeatures.add(request.headers['X-Live-Sync-Features'] ?? '');
    }
    counts.update(path, (n) => n + 1, ifAbsent: () => 1);
    if (['snapshot', 'mutations', 'changes', 'sync'].contains(path)) {
      await Future<void>.delayed(
        const Duration(
          milliseconds: int.fromEnvironment(
            'LIVE_SYNC_RTT_MS',
            defaultValue: 40,
          ),
        ),
      );
    }
    final watch = Stopwatch()..start();
    try {
      sentBytes += request.contentLength ?? 0;
      final response = await inner.send(request);
      final raw = await response.stream.toBytes();
      receivedBytes +=
          int.tryParse(response.headers['content-length'] ?? '') ?? raw.length;
      if (interruptPage && path == 'pull' && response.statusCode == 200) {
        final decoded = jsonDecode(
          utf8.decode(
            response.headers['content-encoding'] == 'gzip'
                ? gzip.decode(raw)
                : raw,
          ),
        );
        if (decoded['has_more'] == true) {
          firstPullChapters.addAll(
            (decoded['changes'] as List)
                .where((v) => v['entity']['kind'] == 'chapter')
                .map((v) => v['entity']['url'] as String),
          );
          pageCursor = decoded['next_cursor'] as String;
          blocked = true;
          interruptPage = false;
        }
      }
      if (interruptSnapshot &&
          path == 'snapshot' &&
          response.statusCode == 200) {
        final decoded = jsonDecode(
          utf8.decode(
            response.headers['content-encoding'] == 'gzip'
                ? gzip.decode(raw)
                : raw,
          ),
        );
        if (decoded['next_page'] != '') {
          firstSnapshotChapters.addAll(
            (decoded['items'] as List)
                .where((v) => v['entity']['kind'] == 'chapter')
                .map((v) => v['entity']['url'] as String),
          );
          snapshotPage = decoded['next_page'];
          blocked = true;
          interruptSnapshot = false;
        }
      }
      final bytes = raw;
      return http.StreamedResponse(
        Stream.value(bytes),
        response.statusCode,
        headers: response.headers,
      );
    } finally {
      requestMicros.update(
        path,
        (n) => n + watch.elapsedMicroseconds,
        ifAbsent: () => watch.elapsedMicroseconds,
      );
    }
  }

  @override
  void close() => inner.close();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const server = String.fromEnvironment('LIVE_SYNC_TEST_URL');
  const settingsTest = bool.fromEnvironment('LIVE_SYNC_SETTINGS');
  const count = int.fromEnvironment('LIVE_SYNC_CHAPTERS', defaultValue: 10000);
  test(
    'large initial upload and fresh-device snapshot preserve every chapter',
    () async {
      final overrides = HttpOverrides.current;
      HttpOverrides.global = null;
      final root = Directory.systemTemp.createTempSync('live_initial');
      final client = _MeasuredClient();
      final api = LiveSyncApiGlitch(client);
      final databases = <Isar>[];
      ProviderContainer? container;
      const password = 'a sufficiently long test password';
      final email =
          'initial-${DateTime.now().microsecondsSinceEpoch}@example.com';
      final sessions = <LiveSyncSessionGlitch>[];
      addTearDown(() async {
        container?.dispose();
        if (sessions.isNotEmpty) {
          await api.request(
            server,
            'account',
            method: 'DELETE',
            token: sessions.first.accessToken,
            body: {'password': password},
          );
        }
        client.close();
        for (final db in databases) {
          await db.close(deleteFromDisk: true);
        }
        root.deleteSync(recursive: true);
        HttpOverrides.global = overrides;
        ExtensionReadingGlitch.current = const {};
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
              const MethodChannel('plugins.flutter.io/path_provider'),
              null,
            );
      });
      await Isar.initializeIsarCore(download: true);
      await api.request(
        server,
        'register',
        body: {'email': email, 'password': password},
      );
      for (var i = 0; i < 2; i++) {
        sessions.add(
          LiveSyncSessionGlitch(
            server,
            await api.request(
              server,
              'login',
              body: {
                'email': email,
                'password': password,
                'device_name': 'initial-$i',
              },
            ),
          ),
        );
        final dir = Directory('${root.path}/$i')..createSync();
        final db = await Isar.open(
          [
            LiveSyncRecordGlitchSchema,
            MangaSchema,
            ChapterSchema,
            SourceSchema,
            SettingsSchema,
            CategorySchema,
            HistorySchema,
            DownloadSchema,
            UpdateSchema,
            SyncChapterAliasGlitchSchema,
          ],
          name: 'initial$i',
          directory: dir.path,
        );
        databases.add(db);
        db.writeTxnSync(() {
          db.settings.putSync(Settings());
          db.sources.putSync(
            Source(
              id: 1,
              name: 'source',
              lang: 'ko',
              isAdded: true,
              sourceCode: 'test',
              repo: Repo(jsonUrl: 'https://example.com/repo'),
            ),
          );
        });
      }
      final a = databases[0];
      a.writeTxnSync(() {
        for (var first = 0; first < count; first += 100) {
          final work = Manga(
            source: 'source',
            sourceId: 1,
            lang: 'ko',
            name: 'work $first',
            link: '/work/$first',
            favorite: true,
            genre: [],
            author: '',
            artist: '',
            imageUrl: '',
            description: '',
            status: Status.ongoing,
          );
          a.mangas.putSync(work);
          for (var n = first; n < first + 100 && n < count; n++) {
            a.chapters.putSync(
              Chapter(
                mangaId: work.id,
                name: 'chapter $n',
                url: '/chapter/$n',
                isRead: n.isEven,
                isBookmarked: n % 3 == 0,
                lastPageRead: '${n % 19 + 1}',
              ),
            );
          }
        }
      });
      for (var device = 0; device < 2; device++) {
        if (settingsTest) {
          await File('${root.path}/$device/glitch_live_sync_settings.json')
              .writeAsString(
                jsonEncode([
                  'hide_recommendations_and_related',
                  'client.hide_chapter_number_notice',
                  'smooth_page_transition',
                  'general_settings',
                  'browse_settings',
                  'extension_reading',
                ]),
              );
          await File(
            '${root.path}/$device/${ExtensionReadingStoreGlitch.fileName}',
          ).writeAsString(
            jsonEncode(device == 0 ? {'11': 'webtoon'} : {'22': 'ltr'}),
          );
          await File('${root.path}/$device/glitch_chapter_number_notice.json')
              .writeAsString(jsonEncode(device == 0));
          await File('${root.path}/$device/glitch_detail_visibility.json')
              .writeAsString(
                jsonEncode({'hideRecommendationsAndRelated': device == 0}),
              );
          await File('${root.path}/$device/glitch_reader_motion.json')
              .writeAsString(jsonEncode({'smoothPageTurns': false}));
          databases[device].writeTxnSync(() {
            if (device == 0) {
              databases[device].sources.putSync(
                databases[device].sources.getSync(1)!..isPinned = true,
              );
            }
            final settings = databases[device].settings.getSync(227)!;
            settings.downloadLocation = '/device/$device/downloads';
            settings.cookiesList = [
              MCookie(host: 'local.example', cookie: 'device-$device'),
            ];
            if (device == 0) {
              settings.userAgent = 'shared-agent';
              settings.autoLibraryUpdateInterval = 24;
              settings.showNSFW = true;
              settings.mangaExtensionsRepo = [
                Repo(
                  name: 'Shared repo',
                  jsonUrl: 'https://repo.invalid/index.json',
                ),
              ];
              settings.animeExtensionsRepo = [
                Repo(
                  name: 'Anime repo',
                  jsonUrl: 'https://repo.invalid/anime.json',
                  hidden: true,
                ),
              ];
              settings.novelExtensionsRepo = [
                Repo(
                  name: 'Novel repo',
                  jsonUrl: 'https://repo.invalid/novel.json',
                ),
              ];
            }
            databases[device].settings.putSync(settings);
          });
        }
        app.isar = databases[device];
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
              const MethodChannel('plugins.flutter.io/path_provider'),
              (_) async => '${root.path}/$device',
            );
        if (settingsTest) await ExtensionReadingGlitch.load();
        final session = sessions[device];
        container = ProviderContainer(
          overrides: [
            liveSyncStoreProviderGlitch.overrideWithValue(
              LiveSyncStoreGlitch(
                read: () async =>
                    jsonEncode({'server': server, 'session': session.data}),
                write: (_) async {},
                readMode: () async => false,
                writeMode: (_) async {},
              ),
            ),
            liveSyncApiProviderGlitch.overrideWithValue(api),
          ],
        );
        await container.read(liveSyncAccountProviderGlitch.notifier).ready;
        final runtime = container.read(liveSyncRuntimeProviderGlitch.notifier);
        client.counts.clear();
        client.requestMicros.clear();
        client.sentBytes = client.receivedBytes = 0;
        final observed = <String, int>{};
        final subscriptions = <StreamSubscription<dynamic>>[];
        if (const bool.fromEnvironment('LIVE_SYNC_OBSERVE_DB')) {
          final db = databases[device];
          final streams = <String, Stream<dynamic>>{
            'settings': db.settings.where().idEqualTo(227).watch(),
            'library': db.mangas
                .where()
                .favoriteItemTypeEqualTo(true, ItemType.manga)
                .watch(),
            'chapters': db.chapters.where().mangaIdEqualToAnyIsRead(1).watch(),
          };
          for (final entry in streams.entries) {
            final subscription = entry.value.listen((_) {
              observed.update(entry.key, (n) => n + 1, ifAbsent: () => 1);
            });
            subscriptions.add(subscription);
            addTearDown(subscription.cancel);
          }
        }
        final watch = Stopwatch()..start();
        final gaps = <int>[];
        var lastTick = watch.elapsedMicroseconds;
        final heartbeat = Timer.periodic(const Duration(milliseconds: 8), (_) {
          final now = watch.elapsedMicroseconds;
          gaps.add(now - lastTick);
          lastTick = now;
        });
        addTearDown(heartbeat.cancel);
        await runtime.start(replace: false, preferLocal: false);
        final prepared = watch.elapsedMilliseconds;
        expect(
          runtime.initialized,
          true,
          reason: container.read(liveSyncRuntimeProviderGlitch).error,
        );
        for (var poll = 0; poll < 30000; poll++) {
          final state = container.read(liveSyncRuntimeProviderGlitch);
          if (!state.busy &&
              runtime.journal!.records
                  .where()
                  .scopeKindEqualTo(session.scope, 'outbox')
                  .isEmptySync()) {
            break;
          }
          if (poll == 29999) fail('initial sync timed out: ${state.error}');
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
        final state = container.read(liveSyncRuntimeProviderGlitch);
        heartbeat.cancel();
        for (final subscription in subscriptions) {
          await subscription.cancel();
        }
        if (subscriptions.isNotEmpty && device == 1) {
          expect(
            observed.keys,
            containsAll(['settings', 'library', 'chapters']),
          );
        }
        gaps.sort();
        // ignore: avoid_print
        debugPrintSynchronously(
          'INITIAL_UI_METRIC ${jsonEncode({'device': device, 'ticks': gaps.length, 'p99_ms': gaps.isEmpty ? 0 : gaps[(gaps.length * .99).floor()] / 1000, 'max_ms': gaps.isEmpty ? 0 : gaps.last / 1000, 'over_16_ms': gaps.where((gap) => gap > 16000).length, 'over_50_ms': gaps.where((gap) => gap > 50000).length, 'observed': observed})}',
        );
        const maxGap = int.fromEnvironment('LIVE_SYNC_MAX_UI_GAP_MS');
        if (maxGap > 0 && gaps.isNotEmpty) {
          expect(
            gaps.last / 1000,
            lessThan(maxGap),
            reason: 'UI event loop stalled',
          );
        }
        expect(state.error, isNull);
        expect(runtime.conflicts, isEmpty);
        expect(runtime.excludedCount, 0);
        expect(databases[device].chapters.countSync(), count);
        final pages = {
          for (final page
              in databases[device].settings
                      .getSync(227)!
                      .chapterPageIndexList ??
                  <ChapterPageIndex>[])
            page.chapterId: page.index,
        };
        for (final chapter
            in databases[device].chapters.where().findAllSync()) {
          final n = int.parse(chapter.url!.split('/').last);
          expect(chapter.isRead, n.isEven);
          expect(chapter.isBookmarked, n % 3 == 0);
          expect(chapter.lastPageRead, '${n % 19 + 1}');
          if (device == 1) {
            expect(pages[chapter.id] ?? 0, n.isEven ? 0 : n % 19);
          }
        }
        // ignore: avoid_print
        debugPrintSynchronously(
          'INITIAL_METRIC ${jsonEncode({'device': device, 'chapters': count, 'prepare_ms': prepared, 'total_ms': watch.elapsedMilliseconds, 'sent_bytes': client.sentBytes, 'received_bytes': client.receivedBytes, 'requests': client.counts, 'request_ms': client.requestMicros.map((k, v) => MapEntry(k, v / 1000))})}',
        );
        if (settingsTest && device == 1) {
          final account = container.read(
            liveSyncAccountProviderGlitch.notifier,
          );
          if (account.supportsSettingEntries) {
            expect(ExtensionReadingGlitch.current, {
              11: ReaderMode.webtoon,
              22: ReaderMode.ltr,
            });
          }
          if (account.supportsBrowsePins) {
            expect(databases[device].sources.getSync(1)!.isPinned, true);
          }
          expect(
            container.read(hideChapterNumberNoticeProviderGlitch).value,
            true,
          );
          expect(container.read(hideDetailDiscoveryGlitchProvider).value, true);
          final shared = databases[device].settings.getSync(227)!;
          expect(shared.userAgent, 'shared-agent');
          expect(container.read(autoLibraryUpdateIntervalStateProvider), 24);
          expect(container.read(showNSFWStateProvider), true);
          void expectRepositories() {
            final settings = databases[device].settings.getSync(227)!;
            expect(
              settings.mangaExtensionsRepo!.single.jsonUrl,
              'https://repo.invalid/index.json',
            );
            expect(
              container!
                  .read(extensionsRepoStateProvider(ItemType.manga))
                  .map((repo) => repo.jsonUrl),
              [
                'https://repo.invalid/index.json',
                'https://repo.invalid/anime.json',
                'https://repo.invalid/novel.json',
              ],
            );
          }

          expectRepositories();
          expect(shared.animeExtensionsRepo!.single.hidden, true);
          expect(
            shared.novelExtensionsRepo!.single.jsonUrl,
            'https://repo.invalid/novel.json',
          );
          expect(shared.downloadLocation, '/device/1/downloads');
          expect(shared.cookiesList!.single.cookie, 'device-1');
          await container
              .read(liveSyncSettingsProviderGlitch.notifier)
              .select('browse_settings', false);
          runtime.wake(immediate: true);
          for (
            var i = 0;
            i < 300 &&
                (container.read(liveSyncRuntimeProviderGlitch).busy ||
                    container.read(liveSyncRuntimeProviderGlitch).pending != 0);
            i++
          ) {
            await Future<void>.delayed(const Duration(milliseconds: 20));
          }
          final peer = sessions.first;
          final info = await api.request(
            server,
            'snapshot',
            protocol: 3,
            token: peer.accessToken,
            body: {},
          );
          final sequence =
              BigInt.parse(info['sequence'] as String) + BigInt.one;
          final settingsFields =
              (info['items'] as List).cast<Map>().firstWhere(
                    (item) => item['entity']['kind'] == 'settings',
                  )['fields']
                  as Map;
          if (container
              .read(liveSyncAccountProviderGlitch.notifier)
              .supportsSettingEntries) {
            expect(
              settingsFields['preference.extension_reading.22']['value']['value'],
              'ltr',
            );
            expect(
              settingsFields['preference.extension_reading']['value']['value'],
              {'11': 'webtoon', '22': 'ltr'},
            );
          }
          final settingsReply = await api.request(
            server,
            'push',
            protocol: 3,
            token: peer.accessToken,
            body: {
              'id': 'settings-${DateTime.now().microsecondsSinceEpoch}',
              'sequence': '$sequence',
              'cursor': info['cursor'],
              'library_epoch': info['library_epoch'],
              'groups': [
                {
                  'entity': {'kind': 'settings', 'url': 'glitch'},
                  'generation': '1',
                  'changes': [
                    for (final entry in <String, dynamic>{
                      'hide_recommendations_and_related': false,
                      'client.hide_chapter_number_notice': false,
                      'smooth_page_transition': false,
                      'ignore_certificate_errors': true,
                      'sync_interval': {'enabled': false, 'minutes': 12},
                      'general.autoLibraryUpdateInterval': 48,
                      'browse.mangaExtensionsRepo': [],
                    }.entries)
                      {
                        'id':
                            'setting-${entry.key.replaceAll('.', '_')}-${DateTime.now().microsecondsSinceEpoch}',
                        'field': 'preference.${entry.key}',
                        'base_revision':
                            settingsFields['preference.${entry.key}']?['revision'] ??
                            '0',
                        'operation': 'set',
                        'value': {'value': entry.value},
                      },
                  ],
                },
              ],
            },
          );
          expect(
            (settingsReply['acks'] as List).map((a) => a['status']),
            everyElement('accepted'),
          );
          runtime.wake(immediate: true);
          for (
            var i = 0;
            i < 300 &&
                container.read(hideDetailDiscoveryGlitchProvider).value !=
                    false;
            i++
          ) {
            await Future<void>.delayed(const Duration(milliseconds: 50));
          }
          expect(
            container.read(hideChapterNumberNoticeProviderGlitch).value,
            false,
          );
          expect(
            container.read(hideDetailDiscoveryGlitchProvider).value,
            false,
          );
          expect(
            container.read(sniFragmentConfigProvider).ignoreCertificateErrors,
            false,
          );
          for (
            var i = 0;
            i < 300 && container.read(liveSyncRuntimeProviderGlitch).busy;
            i++
          ) {
            await Future<void>.delayed(const Duration(milliseconds: 20));
          }
          expect(container.read(autoLibraryUpdateIntervalStateProvider), 48);
          expectRepositories();
          expect(container.read(liveSyncRuntimeProviderGlitch).pending, 0);
          await settingsRepository.update(
            (s) => s.userAgent = 'changed-locally',
          );
          runtime.wake(immediate: true);
          await Future<void>.delayed(const Duration(milliseconds: 100));
          for (
            var i = 0;
            i < 300 &&
                (container.read(liveSyncRuntimeProviderGlitch).busy ||
                    container.read(liveSyncRuntimeProviderGlitch).pending != 0);
            i++
          ) {
            await Future<void>.delayed(const Duration(milliseconds: 20));
          }
          final finalSnapshot = await api.request(
            server,
            'snapshot',
            protocol: 3,
            token: sessions[device].accessToken,
            body: {},
          );
          final finalSettings = (finalSnapshot['items'] as List)
              .cast<Map>()
              .singleWhere(
                (s) =>
                    s['entity']['kind'] == 'settings' &&
                    s['entity']['url'] == 'glitch',
              );
          expect(
            finalSettings['fields']['preference.general.userAgent']['value']['value'],
            'changed-locally',
          );
          expect(
            finalSettings['fields']['preference.sync_interval']['value']['value'],
            {'enabled': false, 'minutes': 12},
          );
          expect(
            finalSettings['fields']['preference.browse.mangaExtensionsRepo']['value']['value'],
            isEmpty,
          );

          expect(
            jsonDecode(
              await File('${root.path}/1/glitch_reader_motion.json')
                  .readAsString(),
            )['smoothPageTurns'],
            false,
          );
        }
        container.dispose();
        container = null;
        const measure = String.fromEnvironment('LIVE_SYNC_MEASURE_COMMAND');
        if (device == 1 && measure.isNotEmpty) {
          final result = await Process.run('python3', [measure]);
          expect(result.exitCode, 0, reason: '${result.stderr}');
          // ignore: avoid_print
          debugPrintSynchronously('STORAGE_METRIC ${result.stdout}');
        }
      }
      if (const bool.fromEnvironment('LIVE_SYNC_MULTIPAGE')) {
        expect(count, greaterThanOrEqualTo(1100));
        final j = LiveSyncJournalGlitch(a, sessions[0].scope);
        final outbox = LiveSyncOutboxGlitch(
          j,
          (body) => api.request(
            server,
            'push',
            token: sessions[0].accessToken,
            body: body,
          ),
        );
        Future<void> drain() async {
          for (var i = 0; i < 100 && await outbox.push(); i++) {}
          expect(outbox.pending(), isEmpty);
        }

        final target = a.chapters
            .filter()
            .urlEqualTo('/chapter/1')
            .findFirstSync()!;
        a.writeTxnSync(() {
          target.isBookmarked = true;
          a.chapters.putSync(target);
          j.captureSync(target);
        });
        await drain();
        a.writeTxnSync(() {
          for (final chapter in a.chapters.where().findAllSync()) {
            if (chapter.id == target.id) continue;
            if (const bool.fromEnvironment('LIVE_SYNC_PAST_GAP') &&
                int.parse(chapter.url!.split('/').last) >= 1100) {
              continue;
            }
            chapter.lastPageRead = '31';
            a.chapters.putSync(chapter);
            j.captureSync(chapter);
          }
        });
        await drain();
        a.writeTxnSync(() {
          target.lastPageRead = '17';
          a.chapters.putSync(target);
          j.captureSync(target);
        });
        await drain();
        app.isar = databases[1];
        if (const bool.fromEnvironment('LIVE_SYNC_FIRST_ACTIVATION')) {
          final receiver = LiveSyncJournalGlitch(
            databases[1],
            sessions[1].scope,
          );
          databases[1].writeTxnSync(() {
            final ready = receiver.getSync('control', 'field_delta_ready');
            if (ready != null) receiver.records.deleteSync(ready.id);
          });
        }
        client.counts.clear();
        client.receivedBytes = client.sentBytes = 0;
        const swap = String.fromEnvironment('LIVE_SYNC_SWAP_COMMAND');
        const pullReturn = String.fromEnvironment(
          'LIVE_SYNC_PULL_RETURN_COMMAND',
        );
        client.interruptPage = swap.isNotEmpty;
        client.pullFeatures.clear();
        ProviderContainer receiverContainer() => ProviderContainer(
          overrides: [
            liveSyncStoreProviderGlitch.overrideWithValue(
              LiveSyncStoreGlitch(
                read: () async =>
                    jsonEncode({'server': server, 'session': sessions[1].data}),
                write: (_) async {},
                readMode: () async => true,
                writeMode: (_) async {},
              ),
            ),
            liveSyncApiProviderGlitch.overrideWithValue(api),
          ],
        );
        container = receiverContainer();
        await container.read(liveSyncAccountProviderGlitch.notifier).ready;
        var runtime = container.read(liveSyncRuntimeProviderGlitch.notifier);
        runtime.wake(immediate: true);
        if (swap.isNotEmpty) {
          for (var i = 0; i < 1500; i++) {
            final saved = runtime.journal?.getSync('control', 'cursor');
            if (client.pageCursor != null &&
                saved != null &&
                jsonDecode(saved.data) == client.pageCursor) {
              break;
            }
            if (i == 1499) fail('intermediate cursor not persisted');
            await Future<void>.delayed(const Duration(milliseconds: 20));
          }
          if (const bool.fromEnvironment('LIVE_SYNC_PENDING_SWAP')) {
            final peer = databases[1];
            final local = peer.chapters
                .filter()
                .urlEqualTo('/chapter/2')
                .findFirstSync()!;
            peer.writeTxnSync(() {
              local.isBookmarked = true;
              peer.chapters.putSync(local);
              runtime.journal!.captureSync(local);
            });
            if (const bool.fromEnvironment('LIVE_SYNC_PREPARED_SWAP')) {
              await expectLater(
                LiveSyncOutboxGlitch(
                  runtime.journal!,
                  (_) async => throw const LiveSyncErrorGlitch('network_error'),
                ).push(),
                throwsA(isA<LiveSyncErrorGlitch>()),
              );
              expect(
                runtime.journal!.getSync('control', 'batch_v3'),
                isNotNull,
              );
            }
          }
          final persisted = runtime.journal!.getSync('control', 'cursor')!.data;
          debugPrintSynchronously(
            'PAGE_BEFORE_SWAP ${jsonEncode({'features': client.pullFeatures, 'cursor_saved': true, 'delta_drain': runtime.journal!.getSync('control', 'delta_drain')?.data})}',
          );
          container.dispose();
          container = null;
          await Future<void>.delayed(const Duration(milliseconds: 200));
          final result = await Process.run('bash', [swap]);
          expect(result.exitCode, 0, reason: '${result.stderr}');
          client.blocked = false;
          if (pullReturn.isNotEmpty) {
            client.pageCursor = null;
            client.interruptPage = true;
          }
          client.interruptSnapshot = const String.fromEnvironment(
            'LIVE_SYNC_SNAPSHOT_SWAP_COMMAND',
          ).isNotEmpty;
          container = receiverContainer();
          await container.read(liveSyncAccountProviderGlitch.notifier).ready;
          runtime = container.read(liveSyncRuntimeProviderGlitch.notifier);
          expect(
            LiveSyncJournalGlitch(
              databases[1],
              sessions[1].scope,
            ).getSync('control', 'cursor')!.data,
            persisted,
          );
          runtime.wake(immediate: true);
        }
        if (pullReturn.isNotEmpty) {
          for (var i = 0; i < 1500; i++) {
            final saved = runtime.journal?.getSync('control', 'cursor');
            if (client.pageCursor != null &&
                saved != null &&
                jsonDecode(saved.data) == client.pageCursor) {
              break;
            }
            if (i == 1499) fail('second intermediate cursor not persisted');
            await Future<void>.delayed(const Duration(milliseconds: 20));
          }
          debugPrintSynchronously('PULL_RETURN second_cursor_saved=true');
          container.dispose();
          container = null;
          await Future<void>.delayed(const Duration(milliseconds: 200));
          final result = await Process.run('bash', [pullReturn]);
          expect(result.exitCode, 0, reason: '${result.stderr}');
          client.blocked = false;
          container = receiverContainer();
          await container.read(liveSyncAccountProviderGlitch.notifier).ready;
          runtime = container.read(liveSyncRuntimeProviderGlitch.notifier);
          runtime.wake(immediate: true);
        }
        String? pastGapUrl;
        const snapshotSwap = String.fromEnvironment(
          'LIVE_SYNC_SNAPSHOT_SWAP_COMMAND',
        );
        if (snapshotSwap.isNotEmpty) {
          for (var i = 0; i < 3000; i++) {
            final saved = runtime.journal?.getSync('control', 'snapshot');
            if (client.snapshotPage != null &&
                saved != null &&
                jsonDecode(saved.data)['page'] == client.snapshotPage) {
              break;
            }
            if (i == 2999) fail('snapshot page not persisted');
            await Future<void>.delayed(const Duration(milliseconds: 20));
          }
          debugPrintSynchronously('SNAPSHOT_INTERRUPTED page_saved=true');
          container.dispose();
          container = null;
          if (const bool.fromEnvironment('LIVE_SYNC_PAST_GAP')) {
            final peer = databases[1];
            final gap = peer.chapters.where().findAllSync().firstWhere(
              (c) =>
                  c.isBookmarked == true &&
                  int.parse(c.url!.split('/').last) >= 1100 &&
                  !client.firstPullChapters.contains(c.url) &&
                  !client.firstSnapshotChapters.contains(c.url),
            );
            pastGapUrl = gap.url;
            expect(
              a.chapters
                  .filter()
                  .urlEqualTo(gap.url!)
                  .findFirstSync()!
                  .isBookmarked,
              true,
            );
            peer.writeTxnSync(() {
              gap.isBookmarked = false;
              peer.chapters.putSync(gap);
            });
            debugPrintSynchronously(
              'PAST_GAP before_cursor=true outside_snapshot_page_one=true',
            );
          }

          await Future<void>.delayed(const Duration(milliseconds: 200));
          if (const bool.fromEnvironment('LIVE_SYNC_PROMOTE_CUT')) {
            final journal = LiveSyncJournalGlitch(
              databases[1],
              sessions[1].scope,
            );
            var progress = Map<String, dynamic>.from(
              jsonDecode(journal.getSync('control', 'snapshot')!.data),
            );
            client.blocked = false;
            final stageWorker = LiveSyncWorkerGlitch(journal);
            try {
              while (progress['downloaded'] != true) {
                final response = await api.request(
                  server,
                  'snapshot',
                  token: sessions[1].accessToken,
                  features: {'lenient_identity'},
                  body: {'page': progress['page']},
                );
                progress = {
                  'protocol': 3,
                  'id': progress['id'],
                  'sequence': response['sequence'],
                  'library_epoch': response['library_epoch'],
                  'page': response['next_page'],
                  'cursor': response['cursor'],
                  'downloaded': response['next_page'] == '',
                };
                await stageWorker.stageSnapshot(response, progress);
              }
            } finally {
              await stageWorker.close();
            }
            final pendingApply = journal.records
                .where()
                .scopeKindEqualTo(journal.scope, 'apply')
                .countSync();
            var writes = 0;
            Future<T> cutWrite<T>(FutureOr<T> Function() action) async {
              if (writes++ ==
                  1 + const int.fromEnvironment('LIVE_SYNC_PROMOTE_BATCHES')) {
                throw StateError(
                  'synthetic interruption after promotion commit',
                );
              }
              return await action();
            }

            await expectLater(
              LiveSyncDatabaseGlitch(
                journal,
                cutWrite,
              ).promoteSnapshot(progress),
              throwsStateError,
            );
            expect(
              jsonDecode(
                journal.getSync('control', 'snapshot')!.data,
              )['promoting'],
              true,
            );
            debugPrintSynchronously(
              'PROMOTE_CUT ${jsonEncode({'pending_apply_before': pendingApply, 'staging': journal.records.where().scopeKindEqualTo(journal.scope, 'staging').countSync(), 'writes': writes - 1})}',
            );
          }
          final result = await Process.run('bash', [snapshotSwap]);
          expect(result.exitCode, 0, reason: '${result.stderr}');
          client.blocked = false;
          container = receiverContainer();
          await container.read(liveSyncAccountProviderGlitch.notifier).ready;
          runtime = container.read(liveSyncRuntimeProviderGlitch.notifier);
          runtime.wake(immediate: true);
        }
        final watch = Stopwatch()..start();
        for (var i = 0; i < 3000; i++) {
          final received = databases[1].chapters
              .filter()
              .urlEqualTo('/chapter/1')
              .findFirstSync();
          if (received?.lastPageRead == '17' &&
              !container.read(liveSyncRuntimeProviderGlitch).busy &&
              (!const bool.fromEnvironment('LIVE_SYNC_PENDING_SWAP') ||
                  runtime.journal!.records
                      .where()
                      .scopeKindEqualTo(sessions[1].scope, 'outbox')
                      .isEmptySync())) {
            break;
          }
          if (i == 2999) {
            fail(
              'multipage timeout: ${container.read(liveSyncRuntimeProviderGlitch).error}',
            );
          }
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
        if (const bool.fromEnvironment('LIVE_SYNC_PROMOTE_CUT')) {
          int mismatches() {
            var missing = 0;
            for (final expected in a.chapters.where().findAllSync()) {
              final actual = databases[1].chapters
                  .filter()
                  .urlEqualTo(expected.url)
                  .findFirstSync();
              final bookmark =
                  const bool.fromEnvironment('LIVE_SYNC_PENDING_SWAP') &&
                      expected.url == '/chapter/2'
                  ? true
                  : expected.isBookmarked;
              if (actual == null ||
                  actual.lastPageRead != expected.lastPageRead ||
                  actual.isRead != expected.isRead ||
                  actual.isBookmarked != bookmark ||
                  actual.name != expected.name) {
                missing++;
              }
            }
            return missing;
          }

          final before = mismatches();
          debugPrintSynchronously('PROMOTE_RECOVERY before=$before');
          for (var attempt = 1; attempt <= 2; attempt++) {
            await runtime.adoptServer();
            for (
              var i = 0;
              i < 1500 && container.read(liveSyncRuntimeProviderGlitch).busy;
              i++
            ) {
              await Future<void>.delayed(const Duration(milliseconds: 20));
            }
            expect(container.read(liveSyncRuntimeProviderGlitch).error, isNull);
            expect(
              File(container.read(liveSyncRuntimeProviderGlitch).backup!)
                  .existsSync(),
              true,
            );
            debugPrintSynchronously(
              'PROMOTE_RECOVERY adopt=$attempt mismatches=${mismatches()}',
            );
          }
          expect(mismatches(), 0);
          if (const bool.fromEnvironment('LIVE_SYNC_EXPECT_AUTO_RECOVERY')) {
            expect(before, 0);
          }
        }
        final received = databases[1].chapters
            .filter()
            .urlEqualTo('/chapter/1')
            .findFirstSync()!;
        expect(received.isBookmarked, true);
        if (pastGapUrl != null) {
          final restored = databases[1].chapters
              .filter()
              .urlEqualTo(pastGapUrl)
              .findFirstSync()!
              .isBookmarked;
          debugPrintSynchronously('PAST_GAP restored=$restored');
          expect(
            restored,
            true,
            reason: 'past missing value must converge through resumed snapshot',
          );
        }
        if (snapshotSwap.isNotEmpty) {
          expect(
            runtime.journal!.getSync('control', 'snapshot'),
            isNull,
            reason: 'interrupted snapshot must finish before sync completes',
          );
          expect(
            runtime.journal!.records
                .where()
                .scopeKindEqualTo(sessions[1].scope, 'staging')
                .countSync(),
            0,
          );
        }
        if (const bool.fromEnvironment('LIVE_SYNC_PENDING_SWAP')) {
          expect(
            databases[1].chapters
                .filter()
                .urlEqualTo('/chapter/2')
                .findFirstSync()!
                .isBookmarked,
            true,
          );
          expect(
            runtime.journal!.records
                .where()
                .scopeKindEqualTo(sessions[1].scope, 'outbox')
                .countSync(),
            0,
          );
        }

        expect(received.lastPageRead, '17');
        expect(
          databases[1].chapters.filter().lastPageReadEqualTo('31').countSync(),
          const bool.fromEnvironment('LIVE_SYNC_PAST_GAP') ? 1099 : count - 1,
        );
        for (final expected in a.chapters.where().findAllSync()) {
          final actual = databases[1].chapters
              .filter()
              .urlEqualTo(expected.url)
              .findFirstSync()!;
          expect(actual.lastPageRead, expected.lastPageRead);
          expect(actual.isRead, expected.isRead);
          expect(
            actual.isBookmarked,
            const bool.fromEnvironment('LIVE_SYNC_PENDING_SWAP') &&
                    expected.url == '/chapter/2'
                ? true
                : expected.isBookmarked,
          );
          expect(actual.name, expected.name);
        }
        if (const bool.fromEnvironment('LIVE_SYNC_COMPARE_RECORDS')) {
          final actual = <String, dynamic>{};
          for (final row
              in runtime.journal!.records
                  .where()
                  .scopeKindEqualTo(sessions[1].scope, 'server')
                  .findAllSync()) {
            final state = jsonDecode(row.data);
            actual[state['id'] as String] = state;
          }
          var page = '';
          var compared = 0;
          do {
            final response = await api.request(
              server,
              'snapshot',
              token: sessions[1].accessToken,
              features: {'lenient_identity'},
              body: {if (page.isNotEmpty) 'page': page},
            );
            for (final expected in response['items'] as List) {
              expect(
                actual[expected['id']],
                expected,
                reason: 'saved server record must match snapshot',
              );
              compared++;
            }
            page = response['next_page'] as String;
          } while (page.isNotEmpty);
          expect(actual.length, compared);
          debugPrintSynchronously('ALL_RECORDS compared=$compared equal=true');
        }
        expect(runtime.journal!.getSync('control', 'cursor'), isNotNull);
        if (const bool.fromEnvironment('LIVE_SYNC_FIRST_ACTIVATION')) {
          expect(
            client.pullFeatures.every(
              (features) => !features.contains('delta'),
            ),
            true,
          );
          expect(
            runtime.journal!.getSync('control', 'field_delta_ready'),
            isNotNull,
          );
        }
        debugPrintSynchronously(
          'MULTIPAGE_METRIC ${jsonEncode({'bookmark': received.isBookmarked, 'progress': received.lastPageRead, 'other_chapters': const bool.fromEnvironment('LIVE_SYNC_PAST_GAP') ? 1099 : count - 1, 'pull_features': client.pullFeatures, 'requests': client.counts, 'received_bytes': client.receivedBytes, 'sent_bytes': client.sentBytes, 'elapsed_ms': watch.elapsedMilliseconds})}',
        );
        container.dispose();
        container = null;
      }
    },
    skip: server.isEmpty,
    timeout: const Timeout(Duration(minutes: 15)),
  );
}
