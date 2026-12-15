import 'dart:convert';
import 'dart:io';

import 'package:bot_toast/bot_toast.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/glitch/repositories/live_sync_journal_glitch.dart';
import 'package:mangayomi/glitch/models/live_sync_record_glitch.dart';
import 'package:isar_community/isar.dart';
import 'package:shiori/shiori.dart';
import 'package:mangayomi/glitch/services/live_sync/share_groups_glitch.dart';
import 'package:mangayomi/glitch/modules/more/settings/live_sync_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/runtime_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/account_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/settings_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/app_settings_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/e2ee_secrets_glitch.dart';
import 'package:mangayomi/models/settings.dart';

class _IdleRuntime extends LiveSyncRuntimeGlitch {
  @override
  LiveSyncStatusGlitch build() => const LiveSyncStatusGlitch();
  bool? chosenServer;
  bool fail = false;
  ({String password, bool reset, bool preferServer})? e2ee;
  @override
  Future<void> enableE2ee(
    String password,
    String account, {
    bool reset = false,
    bool preferServer = false,
  }) async {
    e2ee = (password: password, reset: reset, preferServer: preferServer);
  }

  @override
  Future<void> enableSetting(String group, {required bool preferServer}) async {
    chosenServer = preferServer;
    if (fail) throw const LiveSyncErrorGlitch('network_error');
    await ref.read(liveSyncSettingsProviderGlitch.notifier).select(group, true);
  }

  void busy(bool value) => state = LiveSyncStatusGlitch(busy: value);
}

class _SupportedServer extends LiveSyncAccountGlitch {
  _SupportedServer(this.protocol, {this.groups = false});
  final bool groups;
  @override
  bool get supportsExtensionPreferences => groups;
  @override
  bool get supportsTitleReaderSettings => groups;
  @override
  bool get supportsExtendedSettings => groups;
  @override
  bool get supportsSettings2 => groups;
  @override
  bool get supportsExtensionReading => groups;
  @override
  bool get supportsExtensionUpscale => groups;
  @override
  bool get supportsClientSettings => groups;
  @override
  bool get supportsLibraryUpdate => groups;
  @override
  bool get supportsReaderKeys => groups;
  @override
  bool get supportsPageTranslate => groups;
  @override
  bool get supportsRemoteUpscale => groups;
  @override
  bool get supportsSettingsGroups => protocol == 3 && groups;
  @override
  bool get supportsMangaUpscale => protocol == 3 && groups;
  @override
  bool get supportsDetailVisibility => protocol == 3 && groups;
  final int protocol;
  @override
  int get syncProtocol => protocol;
  @override
  Future<void> negotiate({bool refresh = false}) async {
    if (protocol != 3) throw const LiveSyncErrorGlitch('incompatible_server');
  }

  @override
  LiveSyncStateGlitch build() => const LiveSyncStateGlitch(loaded: true);
}

class _MemorySelection extends LiveSyncSettingsControllerGlitch {
  @override
  Future<Set<String>> build() async => {};
  @override
  Future<void> select(String key, bool enabled) async {
    final values = {...state.requireValue};
    enabled ? values.add(key) : values.remove(key);
    state = AsyncData(values);
  }
}

void main() {
  test(
    'Real-CUGAN is accepted as an upscale setting, unknown modes are not',
    () {
      expect(validLiveSyncSettingGlitch('manga_upscale', 'realcugan'), isTrue);
      expect(validLiveSyncSettingGlitch('manga_upscale', 'realesrgan'), isTrue);
      expect(validLiveSyncSettingGlitch('manga_upscale', 'mangajanai'), isTrue);
      expect(
        validLiveSyncSettingGlitch('library_update', {
          'concurrency': 3,
          'per_source': 10,
        }),
        isTrue,
      );
      expect(
        validLiveSyncSettingGlitch('library_update', {
          'concurrency': 3,
          'per_source': 11,
        }),
        isFalse,
      );
      final remote = {
        'enabled': true,
        'url': 'http://100.88.115.97:8787',
        'token': 'tk',
        'format': 'jpeg',
        'concurrency': 2,
        'mode': 5,
      };
      expect(validLiveSyncSettingGlitch('remote_upscale', remote), isTrue);
      expect(
        validLiveSyncSettingGlitch('remote_upscale', {
          ...remote,
          'concurrency': 10,
        }),
        isTrue,
      );
      expect(
        validLiveSyncSettingGlitch('remote_upscale', {
          ...remote,
          'concurrency': 101,
        }),
        isFalse,
      );
      expect(
        validLiveSyncSettingGlitch('remote_upscale', {...remote, 'mode': 7}),
        isFalse,
      );
      expect(
        validLiveSyncSettingGlitch('remote_upscale', {
          ...remote,
          'format': 'bmp',
        }),
        isFalse,
      );
      expect(validLiveSyncSettingGlitch('manga_upscale', 'unknown'), isFalse);
    },
  );
  test(
    'retired motion selection is ignored without losing other settings',
    () async {
      final root = Directory.systemTemp.createTempSync('retired_motion');
      final file = File('${root.path}/settings.json');
      file.writeAsStringSync(
        jsonEncode(['smooth_page_transition', 'sni_fragmentation']),
      );
      final container = ProviderContainer(
        overrides: [
          liveSyncSettingsFileProviderGlitch.overrideWith((_) async => file),
        ],
      );
      addTearDown(() {
        container.dispose();
        root.deleteSync(recursive: true);
      });
      final later = liveSyncSettingKeysGlitch.difference(
        liveSyncListFormatKeysGlitch,
      );
      expect(await container.read(liveSyncSettingsProviderGlitch.future), {
        'sni_fragmentation',
        ...later,
      });
      final notifier = container.read(liveSyncSettingsProviderGlitch.notifier);
      expect(
        () => notifier.select('smooth_page_transition', true),
        throwsArgumentError,
      );
      await notifier.select('ignore_certificate_errors', true);
      expect(jsonDecode(file.readAsStringSync()), {
        'disabled': liveSyncSettingKeysGlitch.difference({
          'ignore_certificate_errors',
          'sni_fragmentation',
          ...later,
        }).toList()..sort(),
      });
      expect(
        validLiveSyncSettingGlitch('smooth_page_transition', false),
        isTrue,
      );
    },
  );

  test(
    'selection defaults on and concurrent saves preserve individual choices',
    () async {
      final root = Directory.systemTemp.createTempSync('live_settings');
      final file = File('${root.path}/settings.json');
      final container = ProviderContainer(
        overrides: [
          liveSyncSettingsFileProviderGlitch.overrideWith((_) async => file),
        ],
      );
      addTearDown(() {
        container.dispose();
        root.deleteSync(recursive: true);
      });
      expect(
        await container.read(liveSyncSettingsProviderGlitch.future),
        liveSyncSettingKeysGlitch,
      );
      final notifier = container.read(liveSyncSettingsProviderGlitch.notifier);
      await Future.wait([
        for (final key in liveSyncSettingKeysGlitch) notifier.select(key, true),
        notifier.select('hide_recommendations_and_related', true),
        notifier.select('sni_fragmentation', true),
        notifier.select('ignore_certificate_errors', true),
        notifier.select('reader_keys', true),
        notifier.select('reader_keys', false),
      ]);
      expect(
        container.read(liveSyncSettingsProviderGlitch).value,
        liveSyncSettingKeysGlitch.difference({'reader_keys'}),
      );
      expect(jsonDecode(file.readAsStringSync()), {
        'disabled': ['reader_keys'],
      });
    },
  );

  testWidgets('cancel and failed server adoption leave sharing disabled', (
    tester,
  ) async {
    final container = ProviderContainer(
      overrides: [
        liveSyncSettingsProviderGlitch.overrideWith(_MemorySelection.new),
        liveSyncRuntimeProviderGlitch.overrideWith(_IdleRuntime.new),
        liveSyncAccountProviderGlitch.overrideWith(
          () => _SupportedServer(3, groups: true),
        ),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          builder: BotToastInit(),
          navigatorObservers: [BotToastNavigatorObserver()],
          home: const LiveSyncSettingsScreenGlitch(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final tile = find.byKey(const ValueKey('live-sync-share-app'));
    await tester.ensureVisible(tile);
    await tester.tap(tile);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(container.read(liveSyncSettingsProviderGlitch).value, isEmpty);
    final runtime =
        container.read(liveSyncRuntimeProviderGlitch.notifier) as _IdleRuntime;
    expect(runtime.chosenServer, isNull);
    runtime.fail = true;
    await tester.tap(tile);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Use server'));
    await tester.pumpAndSettle();
    expect(runtime.chosenServer, isTrue);
    expect(container.read(liveSyncSettingsProviderGlitch).value, isEmpty);
    BotToast.cleanAll();
    await tester.pumpAndSettle();
  });

  for (final protocol in [2, 3]) {
    testWidgets('group switches handle server protocol $protocol', (
      tester,
    ) async {
      final container = ProviderContainer(
        overrides: [
          liveSyncSettingsProviderGlitch.overrideWith(_MemorySelection.new),
          liveSyncRuntimeProviderGlitch.overrideWith(_IdleRuntime.new),
          liveSyncAccountProviderGlitch.overrideWith(
            () => _SupportedServer(protocol, groups: protocol == 3),
          ),
        ],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            builder: BotToastInit(),
            navigatorObservers: [BotToastNavigatorObserver()],
            home: const LiveSyncSettingsScreenGlitch(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(ExpansionTile), findsNothing);
      expect(
        find.byType(ShioriSwitchRow),
        findsNWidgets(liveSyncShareGroupsGlitch.length + 1),
      );
      (container.read(liveSyncRuntimeProviderGlitch.notifier) as _IdleRuntime)
          .busy(true);
      await tester.pump();
      expect(
        tester
            .widgetList<ShioriSwitchRow>(find.byType(ShioriSwitchRow))
            .every((tile) => tile.onChanged != null),
        isTrue,
      );
      (container.read(liveSyncRuntimeProviderGlitch.notifier) as _IdleRuntime)
          .busy(false);
      expect(container.read(liveSyncSettingsProviderGlitch).value, isEmpty);
      final app = find.byKey(const ValueKey('live-sync-share-app'));
      await tester.tap(app);
      await tester.pumpAndSettle();
      if (protocol == 3) {
        expect(find.text('Use server'), findsOneWidget);
        await tester.tap(find.text('Use this device'));
        await tester.pumpAndSettle();
      }
      final appKeys = liveSyncShareGroupsGlitch
          .singleWhere((g) => g.id == 'app')
          .keys
          .toSet();
      expect(
        container.read(liveSyncSettingsProviderGlitch).value,
        protocol == 3 ? appKeys : <String>{},
      );
      if (protocol == 2) {
        BotToast.cleanAll();
        await tester.pump(const Duration(milliseconds: 300));
      } else {
        expect(tester.widget<ShioriSwitchRow>(app).value, isTrue);
        await tester.tap(app);
        await tester.pumpAndSettle();
        expect(tester.widget<ShioriSwitchRow>(app).value, isFalse);
        expect(container.read(liveSyncSettingsProviderGlitch).value, isEmpty);
      }
      await tester.pumpWidget(const SizedBox());
    });
  }
  for (final supported in [false, true]) {
    testWidgets(
      'every group requires its capabilities and stays independent: $supported',
      (tester) async {
        tester.view.physicalSize = const Size(800, 1600);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final container = ProviderContainer(
          overrides: [
            liveSyncSettingsProviderGlitch.overrideWith(_MemorySelection.new),
            liveSyncRuntimeProviderGlitch.overrideWith(_IdleRuntime.new),
            liveSyncAccountProviderGlitch.overrideWith(
              () => _SupportedServer(3, groups: supported),
            ),
          ],
        );
        addTearDown(container.dispose);
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              builder: BotToastInit(),
              navigatorObservers: [BotToastNavigatorObserver()],
              home: const LiveSyncSettingsScreenGlitch(),
            ),
          ),
        );
        await tester.pumpAndSettle();
        for (final group in liveSyncShareGroupsGlitch) {
          BotToast.cleanAll();
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(ValueKey('live-sync-share-${group.id}')));
          await tester.pumpAndSettle();
          if (supported) {
            await tester.tap(find.text('Use server'));
            await tester.pumpAndSettle();
          }
        }
        final all = {
          for (final group in liveSyncShareGroupsGlitch) ...group.keys,
        };
        expect(all, liveSyncSettingKeysGlitch);
        expect(
          container.read(liveSyncSettingsProviderGlitch).value,
          supported ? all : <String>{},
        );
        if (!supported) {
          expect(
            find.text('Update the server to share these settings.'),
            findsOneWidget,
          );
          BotToast.cleanAll();
          await tester.pump(const Duration(milliseconds: 300));
        } else {
          await tester.tap(find.byKey(const ValueKey('live-sync-share-app')));
          await tester.pumpAndSettle();
          expect(
            container.read(liveSyncSettingsProviderGlitch).value,
            all.difference({
              'video_enhance',
              'sni_fragmentation',
              'ignore_certificate_errors',
              'extension_exit',
            }),
          );
        }
        await tester.pumpWidget(const SizedBox());
      },
    );
  }

  testWidgets('a group switch is on only when every key is selected', (
    tester,
  ) async {
    final container = ProviderContainer(
      overrides: [
        liveSyncSettingsProviderGlitch.overrideWith(_MemorySelection.new),
      ],
    );
    addTearDown(container.dispose);
    await container.read(liveSyncSettingsProviderGlitch.future);
    final settings = container.read(liveSyncSettingsProviderGlitch.notifier);
    await settings.select('reader_keys', true);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          builder: BotToastInit(),
          navigatorObservers: [BotToastNavigatorObserver()],
          home: const LiveSyncSettingsScreenGlitch(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(ExpansionTile), findsNothing);
    expect(find.byType(ShioriSwitchRow), findsNWidgets(8));
    final reader = find.byKey(const ValueKey('live-sync-share-reader'));
    expect(tester.widget<ShioriSwitchRow>(reader).value, isFalse);
    for (final key
        in liveSyncShareGroupsGlitch
            .singleWhere((g) => g.id == 'reader')
            .keys) {
      await settings.select(key, true);
    }
    await tester.pump();
    expect(tester.widget<ShioriSwitchRow>(reader).value, isTrue);
    expect(
      tester
          .widget<ShioriSwitchRow>(
            find.byKey(const ValueKey('live-sync-share-library')),
          )
          .value,
      isFalse,
    );
  });

  test(
    'all shared defaults validate and extended groups round trip independently',
    () {
      final defaults = liveSyncAppSettingsGlitch(Settings());
      for (final entry in defaults.entries) {
        expect(
          validLiveSyncSettingGlitch(entry.key, entry.value),
          isTrue,
          reason: entry.key,
        );
      }
      final source = Settings(
        themeIsDark: true,
        defaultReaderMode: ReaderMode.rtl,
        pagePreloadAmount: 12,
        novelFontSize: 24,
        novelRemoveExtraParagraphSpacing: true,
        defaultPlayBackSpeed: 1.5,
        enableAudioPitchCorrection: false,
        defaultDoubleTapToSkipLength: 20,
        enableHardwareAcceleration: false,
      );
      final values = liveSyncAppSettingsGlitch(source);
      for (final group in liveSyncExtendedSettingGroupsGlitch) {
        final target = Settings(
          downloadLocation: '/device',
          ttsVoice: 'local-voice',
          useMpvConfig: false,
        );
        final selected = Map<String, dynamic>.fromEntries(
          values.entries.where(
            (e) => liveSyncSettingGroupGlitch(e.key) == group,
          ),
        );
        final changed = applyLiveSyncAppSettingsGlitch(target, selected);
        expect(changed, isNotEmpty, reason: group);
        final actual = liveSyncAppSettingsGlitch(target);
        for (final entry in defaults.entries) {
          expect(
            actual[entry.key],
            selected.containsKey(entry.key) ? selected[entry.key] : entry.value,
            reason: entry.key,
          );
        }
        expect(applyLiveSyncAppSettingsGlitch(target, selected), isEmpty);
        expect(target.downloadLocation, '/device');
        expect(target.ttsVoice, 'local-voice');
        expect(target.useMpvConfig, isFalse);
      }
      applyLiveSyncAppSettingsGlitch(source, {
        'appearance.appFontFamily': '',
        'player.enableHardwareAcceleration': 'auto',
        'player.defaultPlayBackSpeed': 2,
      });
      expect(
        liveSyncAppSettingsGlitch(source)
            .containsKey('appearance.appFontFamily'),
        isFalse,
      );
      expect(source.enableHardwareAcceleration, isNull);
      expect(source.defaultPlayBackSpeed, 2.0);
      for (final entry in <String, dynamic>{
        'reader.defaultReaderMode': 999,
        'reader.backgroundColor': 4,
        'novel_reader.novelTextAlign': 4,
        'reader.pagePreloadAmount': 0,
        'appearance.flexSchemeColorIndex': -1,
        'appearance.relativeTimesTamps': 3,
        'appearance.dateFormat': 'invalid',
        'appearance.hideItems': ['/more'],
        'appearance.navigationOrder': ['/browse', '/browse'],
        'appearance.locale': {'languageCode': 1, 'countryCode': ''},
        'novel_reader.novelReaderTheme': 'not-a-color',
        'novel_reader.novelReaderLineHeight': double.nan,
        'player.defaultPlayBackSpeed': double.infinity,
        'player.playerSubtitleSettings': {'fontSize': 45},
        'player.hwdecMode': 'unknown',
        'player.useMpvConfig': true,
        'novel_reader.ttsVoice': 'device-specific',
      }.entries) {
        expect(
          validLiveSyncSettingGlitch(entry.key, entry.value),
          isFalse,
          reason: entry.key,
        );
        expect(
          applyLiveSyncAppSettingsGlitch(source, {entry.key: entry.value}),
          isEmpty,
        );
      }
    },
  );

  test('shared fields validate input and preserve private and device data', () {
    final s = Settings(
      userAgent: 'old-agent',
      downloadLocation: '/device/downloads',
      cookiesList: [MCookie(host: 'private.example', cookie: 'private')],
      chapterPageIndexList: [ChapterPageIndex(chapterId: 42, index: 7)],
    );
    final changed = applyLiveSyncAppSettingsGlitch(s, {
      'general.userAgent': 'shared-agent',
      'general.autoLibraryUpdateInterval': 24,
      'general.doHProviderId': 999.0,
      'browse.showNSFW': true,
      'browse.mangaExtensionsRepo': [
        {
          'name': 'Repo',
          'website': '',
          'jsonUrl': 'https://repo.example/index.json',
          'hidden': false,
        },
      ],
      'general.downloadLocation': '/wrong',
      'general.cookiesList': [],
      'general.chapterPageIndexList': [],
    });
    expect(changed, {
      'general.userAgent',
      'general.autoLibraryUpdateInterval',
      'browse.showNSFW',
      'browse.mangaExtensionsRepo',
    });
    expect(s.doHProviderId, isNot(999));
    expect(s.downloadLocation, '/device/downloads');
    expect(s.cookiesList!.single.cookie, 'private');
    expect(s.chapterPageIndexList!.single.index, 7);
    expect(
      s.mangaExtensionsRepo!.single.jsonUrl,
      'https://repo.example/index.json',
    );
    expect(
      applyLiveSyncAppSettingsGlitch(s, liveSyncAppSettingsGlitch(s)),
      isEmpty,
    );
    expect(
      applyLiveSyncAppSettingsGlitch(s, {
        'browse.mangaExtensionsRepo': [
          {
            'hidden': false,
            'jsonUrl': 'https://repo.example/index.json',
            'website': '',
            'name': 'Repo',
          },
        ],
      }),
      isEmpty,
    );
    for (final entry in {
      'general.userAgent': 'agent\r\nInjected: header',
      'general.customDohUrl': 'http://dns.example/query',
      'general.cfProxyUrl': 'https://user:password@proxy.example',
      'browse.animeExtensionsRepo': [
        {
          'name': '',
          'website': '',
          'jsonUrl': 'file:///private',
          'hidden': false,
        },
      ],
    }.entries) {
      expect(
        validLiveSyncSettingGlitch(entry.key, entry.value),
        false,
        reason: entry.key,
      );
    }
    expect(
      validLiveSyncSettingGlitch('sync_interval', {
        'enabled': true,
        'minutes': 1440,
      }),
      false,
    );
  });

  testWidgets('the E2EE switch asks for a password and stays off without one', (
    tester,
  ) async {
    E2eeSecretsGlitch.reset();
    addTearDown(E2eeSecretsGlitch.reset);
    final directory = Directory.systemTemp.createTempSync('glitch-e2ee-ui');
    final db = await tester.runAsync(() async {
      final overrides = HttpOverrides.current;
      HttpOverrides.global = null;
      try {
        await Isar.initializeIsarCore(download: true);
      } finally {
        HttpOverrides.global = overrides;
      }
      return Isar.open(
        [LiveSyncRecordGlitchSchema],
        directory: directory.path,
        name: 'e2ee-ui',
      );
    });
    db!;
    addTearDown(() async {
      await db.close();
      directory.deleteSync(recursive: true);
    });
    final journal = LiveSyncJournalGlitch(db, '["s","account-x","device-x"]');
    final container = ProviderContainer(
      overrides: [
        liveSyncSettingsProviderGlitch.overrideWith(_MemorySelection.new),
        liveSyncRuntimeProviderGlitch.overrideWith(_IdleRuntime.new),
        liveSyncAccountProviderGlitch.overrideWith(
          () => _SupportedServer(3, groups: true),
        ),
      ],
    );
    addTearDown(container.dispose);
    container.read(liveSyncRuntimeProviderGlitch.notifier).journal = journal;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          builder: BotToastInit(),
          navigatorObservers: [BotToastNavigatorObserver()],
          home: const LiveSyncSettingsScreenGlitch(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final e2ee = find.byKey(const ValueKey('live-sync-e2ee'));
    ShioriSwitchRow row(String id) =>
        tester.widget(find.byKey(ValueKey('live-sync-share-$id')));
    expect(row('ai_api').icon, Symbols.lock_rounded);
    expect(row('assistant').icon, Symbols.lock_rounded);
    expect(row('reader').icon, isNull);
    expect(find.byType(Divider), findsOneWidget);
    expect(tester.widget<ShioriSwitchRow>(e2ee).title, 'E2EE sync');
    await tester.ensureVisible(e2ee);
    await tester.pumpAndSettle();
    expect(tester.widget<ShioriSwitchRow>(e2ee).value, isFalse);
    expect(tester.widget<ShioriSwitchRow>(e2ee).subtitle, isNull);
    expect(find.byKey(const ValueKey('live-sync-e2ee-password')), findsNothing);

    await tester.tap(e2ee);
    await tester.pumpAndSettle();
    expect(find.text('Sync password'), findsNothing);
    expect(find.text('Start initial synchronization.'), findsOneWidget);
    BotToast.cleanAll();
    await tester.pumpAndSettle();

    db.writeTxnSync(
      () =>
          journal.records.putSync(journal.row('control', 'initialized', true)),
    );
    await tester.tap(e2ee);
    await tester.pumpAndSettle();
    expect(find.text('Sync password'), findsOneWidget);
    expect(find.textContaining('cannot be recovered'), findsOneWidget);
    expect(find.text('Start with a new password'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(E2eeSecretsGlitch.enabled, isFalse);
    await tester.tap(e2ee);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'short');
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(E2eeSecretsGlitch.enabled, isFalse);
    expect(tester.widget<ShioriSwitchRow>(e2ee).value, isFalse);
    expect(find.textContaining('at least 8 characters'), findsOneWidget);
    BotToast.cleanAll();
    await tester.pumpAndSettle();

    final runtime =
        container.read(liveSyncRuntimeProviderGlitch.notifier) as _IdleRuntime;
    await tester.tap(e2ee);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'correct horse battery');
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(find.text('Use server'), findsOneWidget);
    expect(find.text('Use this device'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(runtime.e2ee, isNull);
    await tester.tap(e2ee);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'correct horse battery');
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Use server'));
    await tester.pumpAndSettle();
    expect(runtime.e2ee, (
      password: 'correct horse battery',
      reset: false,
      preferServer: true,
    ));
  });
}
