import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:bot_toast/bot_toast.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/eval/model/source_preference.dart';
import 'package:mangayomi/glitch/models/live_sync_record_glitch.dart';
import 'package:mangayomi/glitch/repositories/live_sync_journal_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/account_glitch.dart';
import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/l10n/l10n_delegates.dart';
import 'package:mangayomi/main.dart';
import 'package:mangayomi/models/backup_password_fallback.dart';
import 'package:mangayomi/models/category.dart';
import 'package:mangayomi/models/changed.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/custom_button.dart';
import 'package:mangayomi/models/download.dart';
import 'package:mangayomi/models/history.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/models/sync_preference.dart';
import 'package:mangayomi/models/track.dart';
import 'package:mangayomi/models/track_preference.dart';
import 'package:mangayomi/models/tracker_library_cache.dart';
import 'package:mangayomi/models/update.dart';
import 'package:mangayomi/modules/more/data_and_storage/providers/restore.dart';
import 'package:mangayomi/router/router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../utils/close_toasts_glitch.dart';

class _NoRouterLocation extends RouterCurrentLocationState {
  @override
  String? build() => null;

  @override
  void refresh() {}
}

void main() {
  late Directory directory;
  late LiveSyncJournalGlitch journal;
  late BuildContext ctx;
  late WidgetRef ref;
  late LiveSyncStoreGlitch liveSyncStore;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final overrides = HttpOverrides.current;
    HttpOverrides.global = null;
    try {
      await Isar.initializeIsarCore(download: true);
    } finally {
      HttpOverrides.global = overrides;
    }
  });

  setUp(() async {
    directory = Directory.systemTemp.createTempSync('restore_live_sync');
    isar = await Isar.open(
      [
        LiveSyncRecordGlitchSchema,
        MangaSchema,
        ChangedPartSchema,
        ChapterSchema,
        CategorySchema,
        CustomButtonSchema,
        UpdateSchema,
        HistorySchema,
        DownloadSchema,
        SourceSchema,
        SettingsSchema,
        TrackPreferenceSchema,
        TrackSchema,
        SyncPreferenceSchema,
        SourcePreferenceSchema,
        SourcePreferenceStringValueSchema,
        BackupPasswordFallbackSchema,
        TrackerLibraryCacheSchema,
      ],
      directory: directory.path,
      name: 'restore_live_sync_${directory.path.hashCode}',
    );
    final now = DateTime.now();
    final session = LiveSyncSessionGlitch('https://sync.example', {
      'account_id': 'A',
      'device_id': 'device-A',
      'email': 'A@example.com',
      'access_token': 'access-A',
      'refresh_token': 'refresh-A',
      'access_expires': now.add(const Duration(days: 1)).toIso8601String(),
      'refresh_expires': now.add(const Duration(days: 90)).toIso8601String(),
    });
    journal = LiveSyncJournalGlitch(isar, session.scope);
    isar.writeTxnSync(() {
      isar.settings.putSync(Settings());
      journal.records.putAllSync([
        journal.row('control', 'initialized', true),
        journal.row('control', 'twin_rule', 1),
        journal.row('outbox', '1', {'pending': true}),
      ]);
    });
    liveSyncStore = LiveSyncStoreGlitch(
      read: () async =>
          jsonEncode({'server': session.server, 'session': session.data}),
      write: (_) async {},
      readMode: () async => true,
      writeMode: (_) async {},
    );
  });

  tearDown(() async {
    await isar.close(deleteFromDisk: true);
    if (directory.existsSync()) directory.deleteSync(recursive: true);
  });

  Future<void> pumpShell(WidgetTester tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          routerCurrentLocationStateProvider.overrideWith(
            _NoRouterLocation.new,
          ),
          liveSyncStoreProviderGlitch.overrideWithValue(liveSyncStore),
        ],
        child: MaterialApp(
          builder: BotToastInit(),
          navigatorObservers: [BotToastNavigatorObserver()],
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Consumer(
            builder: (context, widgetRef, _) {
              ctx = context;
              ref = widgetRef;
              return const SizedBox();
            },
          ),
        ),
      ),
    );
  }

  int count(String kind) =>
      journal.records.where().scopeKindEqualTo(journal.scope, kind).countSync();

  void expectJournalUntouched() {
    expect(count('outbox'), 1);
    expect(count('parked'), 0);
    expect(journal.getSync('control', 'initialized'), isNotNull);
  }

  String mangayomiZip(String name, {String? password}) {
    final bytes = ZipEncoder(password: password).encodeBytes(
      Archive()..addFile(
        ArchiveFile.string(
          'mangayomi.backup.db',
          jsonEncode({'version': '2', 'manga': []}),
        ),
      ),
    );
    final path = '${directory.path}/$name';
    File(path).writeAsBytesSync(bytes);
    return path;
  }

  testWidgets('a file that is not a backup leaves the journal alone', (
    tester,
  ) async {
    await pumpShell(tester);
    final path = '${directory.path}/mangayomi_bad.backup';
    File(path).writeAsStringSync('not a zip');
    await tester.runAsync(
      () => ref.read(doRestoreProvider(path: path, context: ctx).future),
    );
    expectJournalUntouched();
    await closeToastsGlitch(tester);
  });

  testWidgets('a cancelled password prompt leaves the journal alone', (
    tester,
  ) async {
    await pumpShell(tester);
    final path = mangayomiZip('mangayomi_locked.backup', password: 'secret');
    await tester.runAsync(() async {
      final restore = ref.read(
        doRestoreProvider(path: path, context: ctx).future,
      );
      final navigator = Navigator.of(ctx, rootNavigator: true);
      for (var i = 0; i < 100 && !navigator.canPop(); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      navigator.pop();
      await expectLater(restore, throwsA(anything));
    });
    expectJournalUntouched();
  });

  testWidgets('a restore that starts parks the outbox', (tester) async {
    await pumpShell(tester);
    final legacy = SyncPreference(
      syncId: 1,
      syncOn: true,
      hostEnabled: true,
      server: 'https://legacy.invalid',
      authToken: 'fixture',
      autoSyncFrequency: 300,
    );
    isar.writeTxnSync(() {
      isar.syncPreferences.putSync(legacy);
      isar.changedParts.putSync(
        ChangedPart(
          actionType: ActionType.removeItem,
          data: '{}',
          clientDate: 1,
        ),
      );
    });
    final path = mangayomiZip('mangayomi_ok.backup');
    await tester.runAsync(
      () => ref.read(doRestoreProvider(path: path, context: ctx).future),
    );
    expect(count('outbox'), 0);
    expect(count('parked'), 1);
    expect(isar.syncPreferences.getSync(1)?.toJson(), legacy.toJson());
    expect(isar.changedParts.countSync(), 1);
    expect(journal.getSync('control', 'initialized'), isNull);
    await closeToastsGlitch(tester);
  });
}
