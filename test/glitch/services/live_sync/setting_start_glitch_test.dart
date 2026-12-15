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
import 'package:mangayomi/models/history.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/models/source.dart';

import 'offline_http_glitch.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'setting starts wait for the running sync and keep the last choice',
    () async {
      final directory = Directory.systemTemp.createTempSync('live_starts');
      final overrides = HttpOverrides.current;
      HttpOverrides.global = null;
      try {
        await Isar.initializeIsarCore(download: true);
      } finally {
        HttpOverrides.global = overrides;
      }
      final db = await Isar.open(
        [
          LiveSyncRecordGlitchSchema,
          MangaSchema,
          ChapterSchema,
          SourceSchema,
          SettingsSchema,
          CategorySchema,
          HistorySchema,
        ],
        directory: directory.path,
        name: 'starts',
      );
      useOfflineHttpGlitch();
      app.isar = db;
      const server = 'https://sync.example';
      final now = DateTime.now();
      final data = {
        'account_id': 'A',
        'device_id': 'device-A',
        'email': 'A@example.com',
        'access_token': 'access-A',
        'refresh_token': 'refresh-A',
        'access_expires': now.add(const Duration(days: 1)).toIso8601String(),
        'refresh_expires': now.add(const Duration(days: 90)).toIso8601String(),
      };
      final journal = LiveSyncJournalGlitch(
        db,
        LiveSyncSessionGlitch(server, data).scope,
      );
      db.writeTxnSync(() {
        db.settings.putSync(Settings());
        journal.records.putAllSync([
          journal.row('control', 'initialized', true),
          journal.row('control', 'twin_rule', 1),
          journal.row('control', 'sync_protocol', 3),
          journal.row('control', 'cursor', 'cursor'),
          journal.row('control', 'conflict_policy', 'server'),
          journal.row('control', 'catalog_repaired', 2),
          journal.row('control', 'ghost_chapters_repaired', true),
          journal.row('control', 'setting_starts', {'library_update': false}),
        ]);
      });
      final selection = File('${directory.path}/selection.json')
        ..writeAsStringSync(
          jsonEncode({
            'disabled': ['library_update', 'reader_keys', 'sni_fragmentation'],
          }),
        );
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/path_provider'),
            (_) async => directory.path,
          );
      final gate = Completer<void>();
      var held = 0, snapshots = 0;
      final container = ProviderContainer(
        overrides: [
          liveSyncSettingsFileProviderGlitch.overrideWith(
            (_) async => selection,
          ),
          liveSyncStoreProviderGlitch.overrideWithValue(
            LiveSyncStoreGlitch(
              read: () async => jsonEncode({'server': server, 'session': data}),
              write: (_) async {},
              readMode: () async => true,
              writeMode: (_) async {},
            ),
          ),
          liveSyncApiProviderGlitch.overrideWithValue(
            LiveSyncApiGlitch(
              MockClient((request) async {
                switch (request.url.path.split('/').last) {
                  case 'info':
                    return http.Response(
                      '{"protocol":3,"capabilities":["sync_v3","accounts"]}',
                      200,
                    );
                  case 'push' || 'pull':
                    held++;
                    await gate.future;
                  case 'snapshot':
                    snapshots++;
                }
                return http.Response('{"error":"unavailable"}', 503);
              }),
            ),
          ),
        ],
      );
      addTearDown(() async {
        container.dispose();
        LiveSyncJournalGlitch.active.remove(db);
        await db.close(deleteFromDisk: true);
        directory.deleteSync(recursive: true);
      });
      Set<String> selected() =>
          container.read(liveSyncSettingsProviderGlitch).value ?? const {};
      Future<void> until(bool Function() done) async {
        final deadline = DateTime.now().add(const Duration(seconds: 20));
        while (!done()) {
          if (DateTime.now().isAfter(deadline)) fail('did not settle');
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
      }

      await container.read(liveSyncAccountProviderGlitch.notifier).ready;
      final runtime = container.read(liveSyncRuntimeProviderGlitch.notifier);
      await until(() => held == 1);
      expect(selected(), contains('library_update'));
      expect(runtime.settingStartsGlitch.value, isEmpty);

      var changes = 0;
      container.listen(liveSyncSettingsProviderGlitch, (_, _) => changes++);
      final first = runtime.enableSetting('reader_keys', preferServer: true);
      final last = runtime.enableSetting('reader_keys', preferServer: false);
      final cancelled = runtime.enableSetting(
        'sni_fragmentation',
        preferServer: false,
      );
      await runtime.cancelSettingStart('sni_fragmentation');
      expect(runtime.settingStartsGlitch.value, {'reader_keys': false});
      await pumpEventQueue();
      expect(container.read(liveSyncRuntimeProviderGlitch).busy, isTrue);
      expect(selected(), isNot(contains('reader_keys')));
      expect(jsonDecode(journal.getSync('control', 'setting_starts')!.data), {
        'reader_keys': false,
      });

      gate.complete();
      await Future.wait([first, last, cancelled]);
      expect(selected(), contains('reader_keys'));
      expect(selected(), isNot(contains('sni_fragmentation')));
      expect(changes, 1);
      expect(snapshots, 0);
      expect(runtime.settingStartsGlitch.value, isEmpty);
      expect(
        jsonDecode(journal.getSync('control', 'setting_starts')!.data),
        {},
      );
      await until(() => !container.read(liveSyncRuntimeProviderGlitch).busy);
    },
  );
}
