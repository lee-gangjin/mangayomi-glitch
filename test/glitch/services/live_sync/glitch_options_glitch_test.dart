import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/services/live_sync/account_glitch.dart';
import 'package:mangayomi/services/live_sync/app_settings_glitch.dart';
import 'package:mangayomi/services/live_sync/glitch_options_glitch.dart';
import 'package:mangayomi/services/live_sync/settings_glitch.dart';
import 'package:mangayomi/services/live_sync/share_groups_glitch.dart';
import 'package:mangayomi/services/wireguard/exit_store_glitch.dart';
import 'package:mangayomi/services/wireguard/exit_tunnels_glitch.dart';
import 'package:mangayomi/services/wireguard/wireguard_tunnel_glitch.dart';

class _Server extends LiveSyncAccountGlitch {
  _Server(this.exit);
  final bool exit;
  @override
  bool get supportsExtensionExit => exit;
  @override
  bool get supportsSettings2 => true;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  late File file;
  final stopped = <int>[];

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('glitch-exit-sync-');
    file = File('${directory.path}/choices.json');
    sourceExitFileGlitch.file = () async => file;
    stopped.clear();
    ExitTunnelsGlitch.instance = ExitTunnelsGlitch(
      tunnels: WireguardTunnelsGlitch(
        startNative: (_) async => (handle: 7, port: 6001),
        stopNative: (handle) {
          stopped.add(handle);
          return true;
        },
        statusNative: (_) =>
            const WireguardStatusGlitch(handshakeAge: Duration.zero),
      ),
      config: (_) async => '',
      answers: (_) async => true,
      setRoute: (_, _) {},
      stamp: (_) => '',
    );
  });
  tearDown(() => directory.deleteSync(recursive: true));

  Future<ProviderContainer> start(
    Map<String, String> choices, {
    bool exit = true,
  }) async {
    await file.writeAsString(jsonEncode(choices));
    await sourceExitFileGlitch.reload();
    final container = ProviderContainer(
      overrides: [
        liveSyncAccountProviderGlitch.overrideWith(() => _Server(exit)),
      ],
    );
    addTearDown(container.dispose);
    await container.read(sourceExitGlitchProvider.future);
    return container;
  }

  Map<String, dynamic> capture(ProviderContainer container) =>
      container.read(Provider((ref) => liveSyncGlitchOptionsGlitch(ref)));

  Future<void> apply(ProviderContainer container, dynamic wire) =>
      container.read(
        Provider(
          (ref) => applyLiveSyncGlitchOptionsGlitch(
            ref,
            (key) => key == 'extension_exit' ? wire : null,
          ),
        ),
      );

  test('extension_exit is in the network group and validates its wire', () {
    expect(liveSyncSettingGroupGlitch('extension_exit'), 'extension_exit');
    expect(
      liveSyncShareGroupsGlitch.singleWhere((g) => g.id == 'extension_exit').keys,
      contains('extension_exit'),
    );
    expect(liveSyncSettingKeysGlitch, contains('extension_exit'));
    expect(
      _Server(false).supportsSharedSettingGlitch('extension_exit'),
      isTrue,
    );
    expect(liveSyncSettings2KeyGlitch('extension_exit'), isTrue);
    expect(
      liveSyncGlitchOptionProvidersGlitch(),
      contains(sourceExitGlitchProvider),
    );
    for (final value in [
      {},
      {'42': 'assistant', '-9': 'node:home'},
      {'42': 'node:${'a' * 100}'},
    ]) {
      expect(validLiveSyncSettingGlitch('extension_exit', value), isTrue);
    }
    for (final value in [
      null,
      [],
      {'42': 'node:'},
      {'42': 'direct'},
      {'42': true},
      {42: 'assistant'},
      {'01': 'assistant'},
      {'x': 'assistant'},
      {'42': 'node:a\nb'},
      {'42': 'node:${'a' * 101}'},
      {
        '42': {'config': '[Interface]'},
      },
      {for (var i = 0; i < 1001; i++) '$i': 'assistant'},
    ]) {
      expect(validLiveSyncSettingGlitch('extension_exit', value), isFalse);
    }
  });

  test('capture and apply round trip, keeping sources not installed', () async {
    final sender = await start({'42': 'assistant', '77': 'node:home'});
    final wire = capture(sender)['extension_exit'];
    expect(wire, {'42': 'assistant', '77': 'node:home'});
    expect(validLiveSyncSettingGlitch('extension_exit', wire), isTrue);

    final receiver = await start({'5': 'node:old'});
    await ExitTunnelsGlitch.instance.portFor('node:old');
    await apply(receiver, wire);
    expect(SourceExitGlitch.current, {42: 'assistant', 77: 'node:home'});
    expect(receiver.read(sourceExitGlitchProvider).value, {
      42: 'assistant',
      77: 'node:home',
    });
    expect(stopped, [7]);
    expect(capture(receiver)['extension_exit'], wire);
    final written = file.lastModifiedSync();
    await apply(receiver, wire);
    expect(file.lastModifiedSync(), written);
  });

  test('invalid values are not applied', () async {
    final container = await start({'42': 'assistant'});
    for (final wire in [
      null,
      {'42': 'direct'},
      {'42': 'node:'},
      {'x': 'assistant'},
    ]) {
      await apply(container, wire);
      expect(SourceExitGlitch.current, {42: 'assistant'});
    }
  });

  test('without the capability nothing is captured or applied', () async {
    final container = await start({'42': 'assistant'}, exit: false);
    expect(capture(container).containsKey('extension_exit'), isFalse);
    await apply(container, {'43': 'node:home'});
    expect(SourceExitGlitch.current, {42: 'assistant'});
  });
}
