import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/glitch/modules/more/settings/live_sync_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/account_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/runtime_glitch.dart';
import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/l10n/l10n_delegates.dart';
import 'package:mangayomi/main.dart' as app;
import 'package:mangayomi/models/changed.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/providers/storage_provider.dart';
import 'package:mangayomi/models/sync_preference.dart';
import 'package:mangayomi/modules/main_view/controllers/main_screen_lifecycle_mixin.dart';
import 'package:mangayomi/modules/more/about/providers/check_for_update.dart';
import 'package:mangayomi/modules/more/data_and_storage/providers/auto_backup.dart';
import 'package:mangayomi/router/router.dart';
import 'package:mangayomi/services/fetch_item_sources.dart';
import 'package:material_ui/material_ui.dart';

class _Shell extends ConsumerStatefulWidget {
  const _Shell();

  @override
  ConsumerState<_Shell> createState() => _State();
}

class _State extends ConsumerState<_Shell>
    with MainScreenLifecycleMixin<_Shell> {
  @override
  void initState() {
    super.initState();
    initLifecycleServices();
  }

  @override
  void dispose() {
    disposeLifecycleServices();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(liveSyncRuntimeProviderGlitch);
    return const SizedBox();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => Isar.initializeIsarCore(download: true));

  late ProviderContainer container;
  late int backups, requests, writes;

  setUp(() async {
    final dir = await Directory.systemTemp.createTemp('sync-upgrade-');
    app.isar = await StorageProvider().initDB(dir.path);
    backups = requests = writes = 0;
    container = ProviderContainer(
      overrides: [
        for (final type in ItemType.values)
          fetchItemSourcesListProvider(
            reFresh: false,
            itemType: type,
          ).overrideWith((_) async {}),
        checkForUpdateProvider.overrideWith((_) async => null),
        checkAndBackupProvider.overrideWith((_) async {
          backups++;
        }),
        liveSyncApiProviderGlitch.overrideWithValue(
          LiveSyncApiGlitch(
            MockClient((_) async {
              requests++;
              throw StateError('Unexpected request');
            }),
          ),
        ),
        liveSyncStoreProviderGlitch.overrideWithValue(
          LiveSyncStoreGlitch(
            read: () async => null,
            readMode: () async => false,
            write: (_) async {
              writes++;
            },
            writeMode: (_) async {
              writes++;
            },
          ),
        ),
      ],
    );
    addTearDown(() async {
      container.dispose();
      await app.isar.close(deleteFromDisk: true);
      await dir.delete(recursive: true);
    });
  });

  for (final upgrade in [false, true]) {
    testWidgets('startup and scheduled work stay local (upgrade=$upgrade)', (
      tester,
    ) async {
      final prefs = SyncPreference.fromJson({
        'syncId': 1,
        'server': 'https://legacy.invalid',
        'authToken': 'fixture',
        'sessionToken': 'fixture',
        'hostEnabled': true,
        'syncOn': true,
        'autoSyncFrequency': 300,
        'lastSync': 1,
      });
      if (upgrade) {
        app.isar.writeTxnSync(() {
          app.isar.syncPreferences.putSync(prefs);
          app.isar.changedParts.putSync(
            ChangedPart(
              actionType: ActionType.removeItem,
              data: '{}',
              clientDate: 1,
            ),
          );
        });
      }
      await tester.pumpWidget(
        UncontrolledProviderScope(container: container, child: const _Shell()),
      );
      await tester.pump(const Duration(minutes: 6));
      await tester.pump();
      expect(backups, 1);
      final account = container.read(liveSyncAccountProviderGlitch);
      expect(account.loaded, isTrue);
      expect(account.liveSelected, isFalse);
      expect(account.session, isNull);
      expect(requests, 0);
      expect(writes, 0);
      expect(
        app.isar.syncPreferences.getSync(1)?.toJson(),
        upgrade ? prefs.toJson() : null,
      );
      expect(app.isar.changedParts.countSync(), upgrade ? 1 : 0);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets(
    'settings and previous links open Live Sync without enabling it',
    (tester) async {
      final router = container.read(routerProvider);
      addTearDown(router.dispose);
      router.go('/settings');
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp.router(
            routerConfig: router,
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('en'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Sync'));
      await tester.tap(find.text('Sync'));
      await tester.pumpAndSettle();
      expect(find.byType(LiveSyncScreenGlitch), findsOneWidget);
      for (final path in ['/deviceSync', '/glitchLiveSync']) {
        router.go('/glitch');
        await tester.pumpAndSettle();
        expect(find.text('Live Sync'), findsNothing);
        expect(find.text('AI API'), findsNothing);
        expect(router.state.uri.path, '/general');
        expect(find.widgetWithText(AppBar, 'General'), findsOneWidget);
        router.go(path);
        await tester.pumpAndSettle();
        expect(router.state.uri.path, '/sync');
        expect(find.text('Use Live Sync'), findsOneWidget);
        expect(find.text('Using existing sync settings'), findsNothing);
      }
      expect(requests, 0);
      expect(writes, 0);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
