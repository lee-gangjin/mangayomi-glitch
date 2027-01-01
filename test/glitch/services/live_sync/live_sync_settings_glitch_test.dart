import 'dart:convert';
import 'dart:io';

import 'package:bot_toast/bot_toast.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/repositories/live_sync_journal_glitch.dart';
import 'package:mangayomi/models/live_sync_record_glitch.dart';
import 'package:isar_community/isar.dart';
import 'package:shiori/shiori.dart';
import 'package:mangayomi/services/live_sync/share_groups_glitch.dart';
import 'package:mangayomi/modules/more/settings/live_sync_glitch.dart';
import 'package:mangayomi/services/live_sync/runtime_glitch.dart';
import 'package:mangayomi/services/live_sync/account_glitch.dart';
import 'package:mangayomi/services/live_sync/settings_glitch.dart';
import 'package:mangayomi/services/live_sync/app_settings_glitch.dart';
import 'package:mangayomi/services/live_sync/e2ee_secrets_glitch.dart';
import 'package:mangayomi/services/live_sync/e2ee_devices_glitch.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/l10n/l10n_delegates.dart';
import 'package:flex_color_scheme/flex_color_scheme.dart';

import 'package:mangayomi/services/upscale/remote_upscale_glitch.dart';

import 'device_server_glitch.dart';

class _IdleRuntime extends LiveSyncRuntimeGlitch {
  @override
  LiveSyncStatusGlitch build() => const LiveSyncStatusGlitch();
  DeviceServerGlitch? remote;
  @override
  E2eeVaultGlitch e2eeVault(LiveSyncJournalGlitch j) =>
      E2eeVaultGlitch(remote!.device('device-x'), j.scope, ref, () => true);
  bool? chosenServer;
  bool fail = false;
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
  void setSession(String token) {
    state = LiveSyncStateGlitch(
      loaded: true,
      session: LiveSyncSessionGlitch('s', {
        'account_id': 'account-x',
        'device_id': 'device-x',
        'email': 'x@example.com',
        'access_token': token,
        'refresh_token': 'refresh',
        'access_expires': '2099-01-01',
        'refresh_expires': '2099-01-01',
      }),
    );
  }

  DeviceServerGlitch? vault;
  @override
  bool supportsE2eeReset = false;
  @override
  bool supportsE2eeResetPasskey = false;
  bool failVerification = false;
  int canceled = 0;
  @override
  Future<ResetVerificationGlitch?> verifyResetPasskey(
    LiveSyncSessionGlitch session,
    E2eeSnapshotGlitch snapshot, {
    required Future<bool> Function(Uri) openBrowser,
    required bool Function() active,
  }) async {
    expect(active(), true);
    if (failVerification) throw const LiveSyncErrorGlitch('passkey_failed');
    return (flow: 'flow', proof: 'P' * 43, expires: vault!.now + 270);
  }

  @override
  Future<void> cancelResetPasskey(
    LiveSyncSessionGlitch session,
    String flow,
  ) async {
    expect(flow, 'flow');
    canceled++;
  }

  @override
  bool get supportsE2eeDevices => vault != null;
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
  for (final ko in [true, false]) {
    testWidgets('only explicit consent shares local secrets (ko=$ko)', (
      tester,
    ) async {
      await tester.pumpWidget(const MaterialApp(home: Scaffold()));
      final context = tester.element(find.byType(Scaffold));
      final keep = ko ? '이 기기에만 저장' : 'Keep on this device only';
      final share = ko ? '다른 기기와 동기화' : 'Sync with other devices';
      final cancel = ko ? '취소' : 'Cancel';
      for (final action in [cancel, 'back', 'escape', 'outside', keep, share]) {
        final result = confirmLocalSecretsGlitch(context, ko);
        await tester.pumpAndSettle();
        expect(tester.widgetList<Text>(find.byType(Text)).map((w) => w.data), [
          keep,
          share,
          cancel,
        ]);
        switch (action) {
          case 'back':
            await tester.binding.handlePopRoute();
          case 'escape':
            await tester.sendKeyEvent(LogicalKeyboardKey.escape);
          case 'outside':
            await tester.tapAt(Offset.zero);
          default:
            await tester.tap(find.text(action));
        }
        await tester.pumpAndSettle();
        expect(find.byType(Dialog), findsNothing);
        expect(
          await result,
          action == share
              ? true
              : action == keep
              ? false
              : null,
        );
      }
    });
  }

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
      final later = liveSyncSettingKeysGlitch.difference({
        ...liveSyncListFormatKeysGlitch,
        ...liveSyncOptInKeysGlitch,
        ...liveSyncSelectionParentsGlitch.keys.where(
          (key) => key != 'ai_models',
        ),
      });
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
        'version': 2,
        'disabled': liveSyncSettingKeysGlitch.difference({
          'ignore_certificate_errors',
          'sni_fragmentation',
          ...later,
          ...liveSyncOptInKeysGlitch,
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
        liveSyncSettingKeysGlitch.difference(liveSyncOptInKeysGlitch),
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
        'version': 2,
        'disabled': ['reader_keys'],
        'enabled': ['extension_cookies'],
      });
    },
  );

  for (final language in ['ko', 'en']) {
    for (final brightness in Brightness.values) {
      testWidgets(
        'menu stays usable at 200 percent on a narrow screen: $language $brightness',
        (tester) async {
          await tester.binding.setSurfaceSize(const Size(320, 640));
          addTearDown(() => tester.binding.setSurfaceSize(null));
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
                locale: Locale(language),
                supportedLocales: AppLocalizations.supportedLocales,
                localizationsDelegates: appLocalizationsDelegates,
                theme: buildShioriTheme(
                  brightness: brightness,
                  colors: brightness == Brightness.light
                      ? FlexColor.schemesList[2].light
                      : FlexColor.schemesList[2].dark,
                  tintSurfaces: false,
                  blendLevel: 10,
                  density: ShioriDensity.phone,
                ),
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(context)
                      .copyWith(textScaler: const TextScaler.linear(2)),
                  child: child!,
                ),
                home: const LiveSyncSettingsScreenGlitch(),
              ),
            ),
          );
          await tester.pumpAndSettle();
          for (final group in liveSyncShareGroupsGlitch) {
            final finder = find.byKey(ValueKey('live-sync-share-${group.id}'));
            await tester.scrollUntilVisible(finder, 300);
            await tester.pumpAndSettle();
            final row = tester.widget<ShioriSwitchRow>(finder);
            expect(row.title, group.label(language == 'ko'));
            expect(row.subtitle, isNull);
            expect(row.value, false);
            expect(tester.takeException(), isNull);
          }
          await tester.scrollUntilVisible(
            find.byKey(const ValueKey('live-sync-e2ee')),
            300,
          );
          expect(tester.takeException(), isNull);
        },
      );
    }
  }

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
    final tile = find.byKey(
      const ValueKey('live-sync-share-sni_fragmentation'),
    );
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
      await tester.binding.setSurfaceSize(const Size(800, 6000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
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
      final app = find.byKey(
        const ValueKey('live-sync-share-sni_fragmentation'),
      );
      await tester.tap(app);
      await tester.pumpAndSettle();
      if (protocol == 3) {
        expect(find.text('Use server'), findsOneWidget);
        await tester.tap(find.text('Use this device'));
        await tester.pumpAndSettle();
      }
      final appKeys = liveSyncShareGroupsGlitch
          .singleWhere((g) => g.id == 'sni_fragmentation')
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
        tester.view.physicalSize = const Size(800, 6000);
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
        final expected = <String>{};
        for (final group in liveSyncShareGroupsGlitch) {
          BotToast.cleanAll();
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(ValueKey('live-sync-share-${group.id}')));
          await tester.pumpAndSettle();
          if (group.keys.every(
            container
                .read(liveSyncAccountProviderGlitch.notifier)
                .supportsSharedSettingGlitch,
          )) {
            await tester.tap(find.text('Use server'));
            await tester.pumpAndSettle();
            expected.addAll(group.keys);
          }
        }
        final all = {
          for (final group in liveSyncShareGroupsGlitch) ...group.keys,
        };
        expect(all, liveSyncSettingKeysGlitch);
        expect(container.read(liveSyncSettingsProviderGlitch).value, expected);
        if (!supported) {
          expect(
            find.text('Update the server to share these settings.'),
            findsOneWidget,
          );
          BotToast.cleanAll();
          await tester.pump(const Duration(milliseconds: 300));
        } else {
          await tester.tap(
            find.byKey(const ValueKey('live-sync-share-sni_fragmentation')),
          );
          await tester.pumpAndSettle();
          expect(
            container.read(liveSyncSettingsProviderGlitch).value,
            all.difference({'sni_fragmentation'}),
          );
        }
        await tester.pumpWidget(const SizedBox());
      },
    );
  }

  testWidgets('a group switch is on only when every key is selected', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(800, 6000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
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
    expect(
      find.byType(ShioriSwitchRow),
      findsNWidgets(liveSyncShareGroupsGlitch.length + 1),
    );
    await settings.select('installed_extensions', true);
    await tester.pump();
    bool checked(String id) => tester
        .widget<ShioriSwitchRow>(find.byKey(ValueKey('live-sync-share-$id')))
        .value;
    expect(checked('installed_extensions'), isTrue);
    expect(checked('extension_preferences'), isFalse);
    expect(checked('browse_settings'), isFalse);
    await settings.select('extension_preferences', true);
    await settings.select('installed_extensions', false);
    await tester.pump();
    expect(checked('installed_extensions'), isFalse);
    expect(checked('extension_preferences'), isTrue);
    expect(checked('browse_settings'), isFalse);
    final reader = find.byKey(const ValueKey('live-sync-share-reader_keys'));
    expect(tester.widget<ShioriSwitchRow>(reader).value, isTrue);
    for (final key
        in liveSyncShareGroupsGlitch
            .singleWhere((g) => g.id == 'reader_keys')
            .keys) {
      await settings.select(key, true);
    }
    await tester.pump();
    expect(tester.widget<ShioriSwitchRow>(reader).value, isTrue);
    expect(
      tester
          .widget<ShioriSwitchRow>(
            find.byKey(const ValueKey('live-sync-share-library_update')),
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
        useFloatingNavigationBar: true,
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

  testWidgets('E2EE requires explicit confirmation after passkey or password', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(800, 6000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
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
    expect(row('extension_cookies').icon, Symbols.lock_rounded);
    expect(row('extension_cookies').title, 'Extension cookies');
    expect(row('extension_cookies').subtitle, isNull);
    expect(row('reader_keys').icon, isNull);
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
    expect(find.byType(TextField), findsNothing);
    expect(
      find.text(
        'E2EE sync is paused. Update the server to use device approval.',
      ),
      findsOneWidget,
    );
    BotToast.cleanAll();
    await tester.pumpAndSettle();
    final runtime =
        container.read(liveSyncRuntimeProviderGlitch.notifier) as _IdleRuntime;
    final server = DeviceServerGlitch();
    runtime.remote = server;
    (container.read(
      liveSyncAccountProviderGlitch.notifier,
    ) as _SupportedServer).vault = server;
    final read = E2eeSecretsGlitch.readStore;
    addTearDown(() => E2eeSecretsGlitch.readStore = read);
    E2eeSecretsGlitch.readStore = () async => jsonEncode({
      e2eeVaultDomainGlitch: 1,
      'scope': 'other',
      'generation': 1,
      'version': 1,
      'seed': 'A' * 43,
      'marks': {},
      'deleted': [],
    });
    final write = E2eeSecretsGlitch.writeStore;
    addTearDown(() => E2eeSecretsGlitch.writeStore = write);
    final original = await E2eeSecretsGlitch.readStore();
    final file = RemoteUpscaleConfigStoreGlitch.fileProvider;
    addTearDown(() => RemoteUpscaleConfigStoreGlitch.fileProvider = file);
    RemoteUpscaleConfigStoreGlitch.fileProvider = () async =>
        throw const FileSystemException();
    var stored = original;
    E2eeSecretsGlitch.readStore = () async => stored;
    E2eeSecretsGlitch.writeStore = (value) async => stored = value;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
      (call) async => null,
    );
    await tester.tap(e2ee);
    await tester.pumpAndSettle();
    expect(server.state['generation'], 1);
    expect(find.byType(SelectableText), findsNothing);
    expect(find.text('I saved the key'), findsNothing);
    expect(tester.widget<ShioriSwitchRow>(e2ee).value, isTrue);
    final old = server.device('old');
    final seed =
        jsonDecode(stored!)['profiles'][journal.scope]['seed'] as String;
    final registered = await old.state();
    stored = original;
    E2eeSecretsGlitch.reset();
    await E2eeSecretsGlitch.load();
    await tester.pumpAndSettle();
    await tester.ensureVisible(e2ee);
    await tester.pumpAndSettle();
    await tester.tap(e2ee);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Use this device'));
    await tester.pumpAndSettle();
    expect(E2eeVaultGlitch.enabledFor('other'), true);
    expect(find.textContaining('recovery', findRichText: true), findsNothing);
    expect(find.byType(SelectableText), findsNothing);
    expect(find.byType(TextField), findsNothing);
    expect(find.text('Reset E2EE'), findsNothing);
    final pending = await old.state();
    final pair = await old.challenge(pending, seed, pending.requests.single);
    Future<void> tick() async {
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
    }

    await tick();
    await old.advance(await old.state(), pair);
    await tick();
    await old.advance(await old.state(), pair);
    expect(find.text(pair.digits!), findsOneWidget);
    expect(find.text('Approve match'), findsNothing);
    await old.reject(await old.state(), seed, pair);
    await tick();
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect((await old.state()).requests.single['id'], isNot(pair.id));
    server.now += 270;
    await tick();
    expect(find.text('The approval request expired.'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(E2eeVaultGlitch.enabledFor(journal.scope), false);
    (server.state['requests'] as List).clear();
    E2eeVaultGlitch.restore({
      e2eeVaultDomainGlitch: 1,
      'scope': journal.scope,
      'generation': 1,
      'version': 1,
      'seed': seed,
      'pin': old.fingerprint(seed, 'vault', registered.vault),
      'marks': {},
      'deleted': [],
    });
    await tester.pumpAndSettle();
    expect(find.text('View recovery key'), findsNothing);
    await tester.ensureVisible(find.text('Revoke all other devices'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Revoke all other devices'));
    await tester.pumpAndSettle();
    expect(find.text('Revoke'), findsOneWidget);
    expect(find.byType(SelectableText), findsNothing);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    for (final matches in [false, true]) {
      final next = await old.request(registered);
      final approve = find.text('Approve device');
      await tester.ensureVisible(approve);
      await tester.pumpAndSettle();
      await tester.tap(approve);
      await tester.pumpAndSettle();
      expect(find.text('Approve match'), findsNothing);
      await old.advance(await old.state(), next);
      await tick();
      await old.advance(await old.state(), next);
      await tick();
      expect(find.text(next.digits!), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
      expect((await old.state()).approvals, isEmpty);
      await tester.tap(
        find.text(matches ? 'Approve match' : 'Reject mismatch'),
      );
      await tester.pumpAndSettle();
      final result = await old.state();
      expect(result.requests, isEmpty);
      if (matches) {
        expect(await old.accept(result, next), seed);
      } else {
        expect(result.approvals, isEmpty);
      }
    }
    final account = container.read(
      liveSyncAccountProviderGlitch.notifier,
    ) as _SupportedServer;
    final revoke = find.text('Revoke all other devices');
    await tester.ensureVisible(revoke);
    await tester.pumpAndSettle();
    await tester.tap(revoke);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Revoke'));
    await tester.pumpAndSettle();
    expect(server.state['generation'], 2);
    expect(find.byType(SelectableText), findsNothing);
    expect(find.text('Reset E2EE'), findsNothing);
    account.supportsE2eeReset = true;
    account.setSession('test-token');
    for (final passkey in [false, true]) {
      account.supportsE2eeResetPasskey = passkey;
      final before = server.state['generation'] as int;
      stored = original;
      E2eeSecretsGlitch.reset();
      await E2eeSecretsGlitch.load();
      for (final confirm in [false, true]) {
        await tester.pumpAndSettle();
        await tester.ensureVisible(e2ee);
        await tester.pumpAndSettle();
        await tester.tap(e2ee);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Use this device'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Reset E2EE'));
        await tester.pumpAndSettle();
        expect((await old.state()).requests, isEmpty);
        expect(find.textContaining('cannot be restored'), findsOneWidget);
        expect(
          tester.widget<TextField>(find.byType(TextField)).obscureText,
          true,
        );
        final verify = find.text('Verify with passkey');
        if (passkey) {
          account.failVerification = true;
          await tester.tap(verify);
          await tester.pumpAndSettle();
          expect(find.textContaining('authentication failed'), findsOneWidget);
          expect(server.state['generation'], before);
          account.failVerification = false;
          await tester.tap(verify);
          await tester.pumpAndSettle();
          expect(find.text('Passkey verified'), findsOneWidget);
          expect(find.byType(TextField), findsNothing);
          expect(server.state['generation'], before);
        } else {
          expect(verify, findsNothing);
          await tester.enterText(find.byType(TextField), 'test-password');
        }
        await tester.pumpAndSettle();
        await tester.tap(find.text(confirm ? 'Reset' : 'Cancel'));
        await tester.pumpAndSettle();
        expect(server.state['generation'], confirm ? before + 1 : before);
        expect(E2eeVaultGlitch.enabledFor(journal.scope), confirm);
        expect(stored, isNot(contains('test-password')));
        expect(stored, isNot(contains('P' * 43)));
      }
    }
    expect(account.canceled, 2);
    final other = LiveSyncJournalGlitch(db, '["s","account-y","device-y"]');
    Map<String, dynamic> profile(String scope) => {
      e2eeVaultDomainGlitch: 1,
      'scope': scope,
      'generation': 1,
      'version': 1,
      'seed': seed,
      'marks': {},
      'deleted': [],
    };
    E2eeVaultGlitch.bind(journal.scope);
    E2eeVaultGlitch.restore({
      'profiles': {
        journal.scope: profile(journal.scope),
        other.scope: profile(other.scope),
      },
    });
    account.setSession('first');
    for (final changeJournal in [false, true]) {
      await tester.pumpAndSettle();
      await tester.ensureVisible(e2ee);
      await tester.tap(e2ee);
      await tester.pumpAndSettle();
      if (changeJournal) {
        runtime.journal = other;
        E2eeVaultGlitch.bind(other.scope);
        account.vault = null;
      } else {
        account.setSession('second');
      }
      final count = server.calls.length;
      await tester.tap(find.text('Use this device'));
      await tester.pumpAndSettle();
      expect(server.calls.length, count);
      expect(E2eeVaultGlitch.enabledFor(journal.scope), isTrue);
      expect(E2eeVaultGlitch.enabledFor(other.scope), isTrue);
    }
  });
}
