import 'dart:io';

import 'package:bot_toast/bot_toast.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/glitch/modules/more/settings/wireguard_screen_glitch.dart';
import 'package:mangayomi/glitch/services/wireguard/exit_store_glitch.dart';
import 'package:mangayomi/glitch/services/wireguard/exit_tunnels_glitch.dart';
import 'package:mangayomi/glitch/services/wireguard/wireguard_tunnel_glitch.dart';
import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/l10n/l10n_delegates.dart';
import 'package:material_ui/material_ui.dart';

const _config =
    '[Interface]\nPrivateKey = c2VjcmV0c2VjcmV0c2VjcmV0c2VjcmV0c2VjcmV0c2U=\n'
    'Address = 10.0.0.2/32\n[Peer]\nPublicKey = cHVi\n'
    'Endpoint = vpn.example:51820\n';

void main() {
  late Directory directory;
  late Map<String, String> secrets;
  late ProviderContainer container;
  late WireguardStatusGlitch status;
  late String? startError;

  Future<void> prepare(WidgetTester tester) async {
    await tester.runAsync(() async {
      directory = await Directory.systemTemp.createTemp('glitch-wg-screen-');
      sourceExitFileGlitch.file = () async =>
          File('${directory.path}/choices.json');
      exitNodesFileGlitch.file = () async =>
          File('${directory.path}/nodes.json');
      await sourceExitFileGlitch.reload();
      await exitNodesFileGlitch.reload();
    });
    secrets = {};
    status = const WireguardStatusGlitch(handshakeAge: Duration(seconds: 5));
    startError = null;
    ExitSecretsGlitch.read = (key) async => secrets[key];
    ExitSecretsGlitch.write = (key, value) async =>
        value == null ? secrets.remove(key) : secrets[key] = value;
    checkWireguardConfigGlitch = (config) =>
        config.contains('[Interface]') ? null : 'not a WireGuard configuration';
    var next = 0;
    ExitTunnelsGlitch.instance = ExitTunnelsGlitch(
      tunnels: WireguardTunnelsGlitch(
        startNative: (_) async {
          if (startError case final error?) {
            throw WireguardExceptionGlitch(error);
          }
          return (handle: ++next, port: 6000 + next);
        },
        stopNative: (_) => true,
        statusNative: (_) => status,
      ),
      config: (_) async => _config,
      setRoute: (_, _) {},
      stamp: (_) => '',
    );
    container = ProviderContainer();
    addTearDown(() {
      container.dispose();
      directory.deleteSync(recursive: true);
    });
  }

  Future<void> show(WidgetTester tester, {String locale = 'en'}) async {
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          builder: BotToastInit(),
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: Locale(locale),
          home: WireguardScreenGlitch(assistantOffered: () async => true),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> until(WidgetTester tester, bool Function() done) async {
    final deadline = DateTime.now().add(const Duration(seconds: 20));
    while (true) {
      await tester.pump(const Duration(milliseconds: 20));
      if (done()) break;
      expect(DateTime.now().isBefore(deadline), isTrue, reason: 'timed out');
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
    }
    await tester.pumpAndSettle();
  }

  Future<ExitNodeGlitch> seed(
    WidgetTester tester,
    String name, {
    Map<int, String> choices = const {},
  }) async => (await tester.runAsync(() async {
    final node = await container
        .read(exitNodesGlitchProvider.notifier)
        .add(name, _config);
    for (final entry in choices.entries) {
      await container
          .read(sourceExitGlitchProvider.notifier)
          .set(entry.key, entry.value);
    }
    return node;
  }))!;

  Future<void> action(WidgetTester tester, String node, String label) async {
    await tester.tap(find.text(node));
    await tester.pumpAndSettle();
    await tester.tap(find.text(label));
    await tester.pumpAndSettle();
  }

  bool hasText(Pattern text) => find.textContaining(text).evaluate().isNotEmpty;

  testWidgets('pasted config is checked before it is saved', (tester) async {
    await prepare(tester);
    await show(tester);
    await tester.tap(find.text('Paste config'));
    await tester.pumpAndSettle();
    final name = find.byKey(const ValueKey('glitch-exit-node-name'));
    final config = find.byKey(const ValueKey('glitch-exit-node-config'));
    await tester.enterText(name, 'home');
    await tester.enterText(config, 'hello');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(
      find.text('Invalid config: not a WireGuard configuration'),
      findsOneWidget,
    );
    expect(exitNodesFileGlitch.current, isEmpty);
    expect(secrets, isEmpty);

    await tester.enterText(config, _config);
    await tester.tap(find.text('Save'));
    await until(tester, () => exitNodesFileGlitch.current.isNotEmpty);
    await until(tester, () => hasText('vpn.example'));
    expect(find.text('home'), findsOneWidget);
    expect(find.text('vpn.example\nNot started'), findsOneWidget);
    expect(find.byKey(const ValueKey('glitch-exit-node-config')), findsNothing);
    expect(secrets.values.single, _config);
    expect(hasText('c2VjcmV0'), isFalse);
    expect(find.text('No exit nodes'), findsNothing);
  });

  testWidgets('rename rewrites the choices that used the old name', (
    tester,
  ) async {
    await prepare(tester);
    await seed(tester, 'home', choices: {7: 'node:home', 8: 'assistant'});
    await show(tester);
    await action(tester, 'home', 'Rename');
    await tester.enterText(
      find.byKey(const ValueKey('glitch-exit-node-name')),
      'tokyo',
    );
    await tester.tap(find.text('Save'));
    await until(tester, () => SourceExitGlitch.current[7] == 'node:tokyo');
    expect(SourceExitGlitch.current, {7: 'node:tokyo', 8: 'assistant'});
    expect(exitNodesFileGlitch.current.single.name, 'tokyo');
    expect(find.text('tokyo'), findsOneWidget);
  });

  testWidgets('delete states how many sources stop loading', (tester) async {
    await prepare(tester);
    await seed(tester, 'home', choices: {7: 'node:home', 8: 'node:home'});
    await show(tester);
    await action(tester, 'home', 'Delete');
    expect(
      find.text(
        'home is deleted. 2 sources using it stop loading until another exit is chosen.',
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(exitNodesFileGlitch.current, hasLength(1));
    await action(tester, 'home', 'Delete');
    await tester.tap(find.text('Delete').last);
    await until(tester, () => exitNodesFileGlitch.current.isEmpty);
    expect(secrets, isEmpty);
    expect(find.text('No exit nodes'), findsOneWidget);
  });

  testWidgets('status line follows the tunnel while the screen is shown', (
    tester,
  ) async {
    await prepare(tester);
    final node = await seed(tester, 'home');
    await show(tester);
    await until(tester, () => hasText('Not started'));

    startError = 'Endpoint could not be resolved';
    await action(tester, 'home', 'Test connection');
    await until(tester, () => hasText('Endpoint could not be resolved'));
    expect(
      find.text('vpn.example\nEndpoint could not be resolved'),
      findsOneWidget,
    );
    await tester.pump(const Duration(seconds: 7));

    startError = null;
    await action(tester, 'home', 'Test connection');
    await until(tester, () => hasText('Connected'));
    expect(
      find.text('vpn.example\nConnected · last handshake 5 s ago'),
      findsOneWidget,
    );
    expect(find.text('home: handshake succeeded'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));

    status = const WireguardStatusGlitch(handshakeAge: Duration(minutes: 3));
    await tester.pump(const Duration(seconds: 1));
    expect(
      find.text('vpn.example\nConnected · last handshake 3 min ago'),
      findsOneWidget,
    );
    status = const WireguardStatusGlitch(error: 'udp send: broken');
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('vpn.example\nudp send: broken'), findsOneWidget);
    ExitTunnelsGlitch.instance.stop(node.exit);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('vpn.example\nNot started'), findsOneWidget);
  });
}
