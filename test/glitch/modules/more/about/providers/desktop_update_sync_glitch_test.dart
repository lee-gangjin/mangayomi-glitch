import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mangayomi/main.dart' as app;
import 'package:mangayomi/glitch/modules/more/about/providers/desktop_update_dialog_glitch.dart';
import 'package:mangayomi/glitch/services/app_exit_glitch.dart';
import 'package:mangayomi/glitch/services/desktop_update_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/account_glitch.dart';
import 'package:mangayomi/glitch/services/sync/sync_worker_glitch.dart';
import 'package:mangayomi/models/changed.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/models/sync_preference.dart';
import 'package:mangayomi/providers/storage_provider.dart';
import 'package:mangayomi/services/sync_server.dart';
import 'package:mangayomi_sync/mangayomi_sync.dart';

class _Updater extends DesktopUpdaterGlitch {
  int installs = 0;
  int aborts = 0;
  @override
  bool get canInstall => true;
  @override
  Future<void> prepare(
    String version,
    void Function(int, int) progress,
  ) async {}
  @override
  Future<void> install() async {
    installs++;
    if (installs == 1) throw StateError('helper could not start');
  }

  @override
  void abortInstall() => aborts++;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'update waits for a sent deletion before closing and restarting',
    (tester) async {
      final previousHttp = HttpOverrides.current;
      HttpOverrides.global = null;
      late Completer<void> sent;
      late Completer<void> release;
      final requests = <Map<String, dynamic>>[];
      final engine = SyncEngine(MemorySyncStore());
      final row = <String, dynamic>{
        'clientId': 1,
        'source': 'Demo',
        'link': '/title',
        'itemType': 'MANGA',
        'name': 'Title',
        'updatedAt': 10,
      };
      engine.handle({
        'manga': [row],
      });
      late Directory directory;
      late HttpServer server;
      late ProviderContainer container;
      Future<bool>? syncing;
      var syncFinished = false;
      var closes = 0;
      final updater = _Updater();
      const window = MethodChannel('window_manager');
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(window, (call) async {
        if (call.method == 'destroy' || call.method == 'close') closes++;
        return call.method == 'isFullScreen' ? true : null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(window, null));

      ProviderContainer providers() => ProviderContainer(
        overrides: [
          liveSyncStoreProviderGlitch.overrideWithValue(
            LiveSyncStoreGlitch(
              read: () async => null,
              write: (_) async {},
              readMode: () async => false,
              writeMode: (_) async {},
            ),
          ),
        ],
      );

      await tester.runAsync(() async {
        sent = Completer<void>();
        release = Completer<void>();
        await Isar.initializeIsarCore(download: true);
        directory = await Directory.systemTemp.createTemp('shiner-sync-exit-');
        app.isar = await StorageProvider().initDB(directory.path);
        GlitchSyncWorker.active = await GlitchSyncWorker.start(
          dbPath: directory.path,
          initCore: true,
          allowWithoutRootToken: true,
        );
        server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        server.listen((request) async {
          request.response.headers.contentType = ContentType.json;
          if (request.uri.path == '/api/version') {
            request.response.write(
              jsonEncode({
                'supported': ['1'],
              }),
            );
          } else {
            final body = jsonDecode(
              await utf8.decoder.bind(request).join(),
            ) as Map<String, dynamic>;
            requests.add(body);
            final response = engine.handle(body);
            if (!sent.isCompleted) {
              sent.complete();
              await release.future;
            }
            request.response.write(jsonEncode(response));
          }
          await request.response.close();
        });
        app.isar.writeTxnSync(() {
          app.isar.settings.putSync(Settings()..id = 227);
          app.isar.syncPreferences.putSync(
            SyncPreference(
              syncId: 1,
              server: 'http://127.0.0.1:${server.port}',
              authToken: 'isolated-test',
            ),
          );
          app.isar.changedParts.putSync(
            ChangedPart(
              actionType: ActionType.removeItem,
              clientId: 1,
              data: '',
              clientDate: 1,
            ),
          );
        });
        container = providers();
        await container.read(liveSyncAccountProviderGlitch.notifier).ready;
        syncing = container
            .read(syncServerProvider(syncId: 1).notifier)
            .startSync(null, true)
            .whenComplete(() => syncFinished = true);
        await sent.future.timeout(const Duration(seconds: 10));
      });

      Future<void> flushSync() async {
        for (var i = 0; i < 100 && !syncFinished; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 5)),
          );
          await tester.pump(const Duration(milliseconds: 1));
        }
      }

      addTearDown(() async {
        AppExitGlitch.cancel();
        if (!release.isCompleted) release.complete();
        await flushSync();
        await tester.runAsync(() async {
          await GlitchSyncWorker.stopActive();
          container.dispose();
          await server.close(force: true);
          await app.isar.close();
          HttpOverrides.global = previousHttp;
        });
      });

      await tester.pumpWidget(
        MaterialApp(
          home: DesktopUpdateDialogGlitch(version: '0.9.674', updater: updater),
        ),
      );
      await tester.tap(find.text('Download'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Install and restart'));
      for (var i = 0; i < 8; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 5)),
        );
        await tester.pump(const Duration(milliseconds: 1));
      }
      expect(requests.single['deleted'], {
        'manga': [1],
      });
      expect(app.isar.changedParts.countSync(), 1);
      expect(
        updater.installs,
        0,
        reason: 'the deletion response is still pending',
      );
      expect(closes, 0);

      await tester.runAsync(() => AppExitGlitch.close(user: true));
      expect(updater.installs, 0);
      expect(closes, 0);

      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.text('Ready to install.'), findsOneWidget);
      expect(updater.installs, 0);
      expect(closes, 0);
      await tester.tap(find.text('Install and restart'));
      await tester.tap(find.text('Install and restart'));
      await tester.pump(const Duration(seconds: 10));
      expect(find.text('Preparing to restart.'), findsOneWidget);
      expect(updater.installs, 0);
      expect(closes, 0);
      expect(app.isar.changedParts.countSync(), 1);

      release.complete();
      await flushSync();
      expect(syncFinished, isTrue);
      expect(await tester.runAsync(() => syncing!), isTrue);
      await tester.pumpAndSettle();
      expect(updater.installs, 1);
      expect(updater.aborts, 1);
      expect(closes, 0);
      expect(find.text('Ready to install.'), findsOneWidget);
      expect(app.isar.changedParts.countSync(), 0);
      await tester.runAsync(() async {
        GlitchSyncWorker.active = await GlitchSyncWorker.start(
          dbPath: directory.path,
          initCore: true,
          allowWithoutRootToken: true,
        );
        syncFinished = false;
        syncing = container
            .read(syncServerProvider(syncId: 1).notifier)
            .startSync(null, true)
            .whenComplete(() => syncFinished = true);
      });
      await flushSync();
      expect(await tester.runAsync(() => syncing!), isTrue);
      expect(requests, hasLength(2));
      await tester.tap(find.text('Install and restart'));
      await tester.tap(find.text('Install and restart'));
      for (var i = 0; i < 200 && closes == 0; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 5)),
        );
        await tester.pump(const Duration(milliseconds: 1));
      }
      await tester.pumpAndSettle();
      expect(updater.installs, 2);
      expect(closes, 1);
      tester.binding.platformDispatcher
        ..onBeginFrame = null
        ..onDrawFrame = null;
      await tester.runAsync(() async {
        expect(
          await container
              .read(syncServerProvider(syncId: 1).notifier)
              .startSync(null, true),
          isFalse,
        );
      });
      expect(requests, hasLength(2));
      await tester.pumpWidget(const SizedBox());
      AppExitGlitch.cancel();

      await tester.runAsync(() async {
        container.dispose();
        await app.isar.close();
        app.isar = await StorageProvider().initDB(directory.path);
        GlitchSyncWorker.active = await GlitchSyncWorker.start(
          dbPath: directory.path,
          initCore: true,
          allowWithoutRootToken: true,
        );
        container = providers();
        engine.handle({
          'manga': [
            {...row, 'updatedAt': DateTime.now().millisecondsSinceEpoch},
          ],
        });
        syncFinished = false;
        syncing = container
            .read(syncServerProvider(syncId: 1).notifier)
            .startSync(null, true)
            .whenComplete(() => syncFinished = true);
      });
      await flushSync();
      expect(syncFinished, isTrue);
      expect(await tester.runAsync(() => syncing!), isTrue);
      expect((requests.last['deleted'] as Map?)?['manga'], isNull);
      expect(engine.handle({})['manga'], hasLength(1));
    },
  );
}
