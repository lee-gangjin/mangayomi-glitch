import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/glitch/models/live_sync_record_glitch.dart';
import 'package:mangayomi/glitch/repositories/live_sync_journal_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/account_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/runtime_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/settings_glitch.dart';
import 'package:mangayomi/main.dart' as app;
import 'package:mangayomi/models/category.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/download.dart';
import 'package:mangayomi/models/history.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/services/crash_report.dart';

import 'offline_http_glitch.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  late Isar db;
  final paths = <String>[];
  Future<void> Function()? onPull;

  setUp(() async {
    paths.clear();
    onPull = null;
    root = Directory.systemTemp.createTempSync('live_replace_errors');
    final overrides = HttpOverrides.current;
    HttpOverrides.global = null;
    try {
      await Isar.initializeIsarCore(download: true);
    } finally {
      HttpOverrides.global = overrides;
    }
    db = await Isar.open(
      [
        LiveSyncRecordGlitchSchema,
        MangaSchema,
        ChapterSchema,
        SourceSchema,
        SettingsSchema,
        CategorySchema,
        HistorySchema,
        DownloadSchema,
      ],
      directory: root.path,
      name: 'replace_errors',
    );
    app.isar = db;
    db.writeTxnSync(() => db.settings.putSync(Settings()));
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          null,
        );
    await Future<void>.delayed(const Duration(milliseconds: 200));
    await db.close(deleteFromDisk: true);
    root.deleteSync(recursive: true);
  });

  Future<LiveSyncRuntimeGlitch> runtime({
    bool brokenSettings = false,
    bool initialized = false,
    bool twinRule = true,
    required String supportPath,
  }) async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (_) async => supportPath,
        );
    final now = DateTime.now();
    final session = {
      'account_id': 'A',
      'device_id': 'device-A',
      'email': 'A@example.com',
      'access_token': 'access-A',
      'refresh_token': 'refresh-A',
      'access_expires': now.add(const Duration(days: 1)).toIso8601String(),
      'refresh_expires': now.add(const Duration(days: 90)).toIso8601String(),
    };
    final api = LiveSyncApiGlitch(
      MockClient((request) async {
        final path = request.url.path.split('/').last;
        paths.add(path);
        if (path == 'info') {
          return http.Response(
            jsonEncode({
              'protocol': 3,
              'sync_ready': true,
              'capabilities': ['accounts', 'sync_v3', 'library_replace'],
            }),
            200,
          );
        }
        if (path == 'pull') {
          await onPull?.call();
          return http.Response(
            '{"changes":[],"next_cursor":"1","has_more":false}',
            200,
          );
        }
        if (path == 'push') {
          final body = jsonDecode(request.body);
          return http.Response(
            jsonEncode({
              'id': body['id'],
              'sequence': body['sequence'],
              'states': [],
              'acks': [
                for (final group in body['groups'])
                  for (final change in group['changes'])
                    {'id': change['id'], 'status': 'accepted', 'revision': '1'},
              ],
            }),
            200,
          );
        }
        if (path == 'summary') {
          return http.Response('{"library_works":0,"read_chapters":0}', 200);
        }
        return http.Response('{"error":"unavailable"}', 503);
      }),
    );
    if (initialized) {
      final journal = LiveSyncJournalGlitch(
        db,
        LiveSyncSessionGlitch('https://sync.example', session).scope,
      );
      db.writeTxnSync(
        () => journal.records.putAllSync([
          journal.row('control', 'initialized', true),
          journal.row('control', 'sync_protocol', 3),
          journal.row('control', 'cursor', '0'),
          journal.row('control', 'conflict_policy', 'server'),
          journal.row('control', 'catalog_repaired', 2),
          journal.row('control', 'ghost_chapters_repaired', true),
          if (twinRule) journal.row('control', 'twin_rule', 1),
        ]),
      );
    }
    final container = ProviderContainer(
      overrides: [
        liveSyncStoreProviderGlitch.overrideWithValue(
          LiveSyncStoreGlitch(
            read: () async => jsonEncode({
              'server': 'https://sync.example',
              'session': session,
            }),
            write: (_) async {},
            readMode: () async => initialized,
            writeMode: (_) async {},
          ),
        ),
        liveSyncApiProviderGlitch.overrideWithValue(api),
        if (brokenSettings)
          liveSyncSettingsProviderGlitch.overrideWith(_BrokenSelection.new),
      ],
    );
    addTearDown(container.dispose);
    await container.read(liveSyncAccountProviderGlitch.notifier).ready;
    final runtime = container.read(liveSyncRuntimeProviderGlitch.notifier);
    await Future<void>.delayed(const Duration(milliseconds: 300));
    return runtime;
  }

  Future<LiveSyncStatusGlitch> settled(LiveSyncRuntimeGlitch runtime) async {
    for (var i = 0; i < 500; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
      final state = runtime.state;
      if (!state.busy && !runtime.initializing) return state;
    }
    fail('did not settle');
  }

  test(
    'unreadable settings keep settings_unavailable on both start paths',
    () async {
      final r = await runtime(brokenSettings: true, supportPath: root.path);
      await r.adoptLocal();
      expect((await settled(r)).error, 'settings_unavailable');
      await r.start(replace: false, preferLocal: false);
      expect((await settled(r)).error, 'settings_unavailable');
      expect(paths, isNot(contains('replace-library')));
      expect(paths, isNot(contains('snapshot')));
    },
  );

  test(
    'a failure while preparing the replacement stays visible and is logged',
    () async {
      final blocker = File('${root.path}/blocker')..writeAsStringSync('');
      final r = await runtime(supportPath: blocker.path);
      await r.adoptLocal();
      expect((await settled(r)).error, 'sync_failed');
      expect(
        CrashReports.reports.any(
          (report) => report.source == 'live_sync replace',
        ),
        isTrue,
      );
      expect(paths, isNot(contains('replace-library')));
    },
  );

  test(
    'a failed replacement stays visible after the sync that follows',
    () async {
      useOfflineHttpGlitch();
      final blocker = File('${root.path}/blocker')..writeAsStringSync('');
      final r = await runtime(initialized: true, supportPath: blocker.path);
      await settled(r);
      paths.clear();
      await r.adoptLocal();
      for (var i = 0; i < 500 && !paths.contains('pull'); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      expect(paths, contains('pull'));
      expect((await settled(r)).error, 'sync_failed');
      expect(r.state.lastSync, isNotNull);
    },
  );

  test('an account synced before the twin rule takes a snapshot', () async {
    useOfflineHttpGlitch();
    final r = await runtime(
      initialized: true,
      twinRule: false,
      supportPath: root.path,
    );
    await settled(r);
    expect(paths, contains('snapshot'));
  });

  test('a replacement and its preview wait for a running sync', () async {
    useOfflineHttpGlitch();
    final r = await runtime(initialized: true, supportPath: root.path);
    await settled(r);
    final pulling = Completer<void>(), release = Completer<void>();
    onPull = () {
      onPull = null;
      pulling.complete();
      return release.future;
    };
    r.wake(immediate: true);
    await pulling.future;
    final preview = r.preview();
    final replaced = r.adoptLocal();
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(paths, isNot(contains('summary')));
    release.complete();
    expect(await preview, isNotNull);
    await replaced;
    expect(paths, contains('replace-library'));
    expect((await settled(r)).error, 'unavailable');
    expect(
      CrashReports.reports.any(
        (report) =>
            report.source == 'live_sync replace' &&
            report.error.toString().contains('unavailable'),
      ),
      isTrue,
    );
  });
}

class _BrokenSelection extends LiveSyncSettingsControllerGlitch {
  @override
  Future<Set<String>> build() => Future.error(const FormatException());
}
