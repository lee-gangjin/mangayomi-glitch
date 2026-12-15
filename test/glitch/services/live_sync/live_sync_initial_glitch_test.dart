import 'package:mangayomi/glitch/providers/chapter_number_notice_glitch.dart';
import 'package:mangayomi/glitch/modules/more/settings/detail_visibility_glitch.dart';

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'package:mangayomi/glitch/modules/reader_common/reader_motion_glitch.dart';
import 'package:mangayomi/glitch/services/http/sni_fragment_glitch.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/main.dart' as app;
import 'package:mangayomi/models/category.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/download.dart';
import 'package:mangayomi/models/history.dart';
import 'package:mangayomi/glitch/models/live_sync_record_glitch.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/models/update.dart';
import 'package:mangayomi/glitch/models/sync_chapter_alias_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/account_glitch.dart';
import 'package:mangayomi/glitch/services/extension_reading_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/runtime_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/settings_glitch.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:mangayomi/providers/general_state_provider.dart';
import 'package:mangayomi/providers/browse_state_provider.dart';

class _MeasuredClient extends http.BaseClient {
  final inner = IOClient(HttpClient()..autoUncompress = false);
  int sentBytes = 0, receivedBytes = 0;
  final counts = <String, int>{};
  final requestMicros = <String, int>{};
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final path = request.url.path.split('/').last;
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
      final originalPageTurnDuration = GlitchReaderMotion.pageTurnDuration;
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
        print(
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
        print(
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
          expect(
            container
                .read(extensionsRepoStateProvider(ItemType.manga))
                .single
                .jsonUrl,
            'https://repo.invalid/index.json',
          );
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
          expect(GlitchReaderMotion.pageTurnDuration, originalPageTurnDuration);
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
          expect(GlitchReaderMotion.pageTurnDuration, originalPageTurnDuration);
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
          expect(
            container
                .read(extensionsRepoStateProvider(ItemType.manga))
                .single
                .jsonUrl,
            'https://repo.invalid/index.json',
          );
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
          print('STORAGE_METRIC ${result.stdout}');
        }
      }
    },
    skip: server.isEmpty,
    timeout: const Timeout(Duration(minutes: 15)),
  );
}
