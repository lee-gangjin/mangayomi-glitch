import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/services/wireguard/exit_route_glitch.dart';
import 'package:mangayomi/services/wireguard/exit_store_glitch.dart';
import 'package:mangayomi/services/wireguard/exit_tunnels_glitch.dart';
import 'package:mangayomi/services/wireguard/wireguard_tunnel_glitch.dart';
import 'package:mangayomi/models/page.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/models/video.dart';

void main() {
  late Directory directory;
  late Map<String, String> secrets;
  late List<int> stopped;
  late ProviderContainer container;

  File choices() => File('${directory.path}/choices.json');
  File nodes() => File('${directory.path}/nodes.json');

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('glitch-exit-store-');
    secrets = {};
    stopped = [];
    sourceExitFileGlitch.file = () async => choices();
    exitNodesFileGlitch.file = () async => nodes();
    await sourceExitFileGlitch.reload();
    await exitNodesFileGlitch.reload();
    ExitSecretsGlitch.read = (key) async => secrets[key];
    ExitSecretsGlitch.write = (key, value) async =>
        value == null ? secrets.remove(key) : secrets[key] = value;
    var next = 0;
    ExitTunnelsGlitch.instance = ExitTunnelsGlitch(
      tunnels: WireguardTunnelsGlitch(
        startNative: (_) async => (handle: ++next, port: 6000 + next),
        stopNative: (handle) {
          stopped.add(handle);
          return true;
        },
        statusNative: (_) =>
            const WireguardStatusGlitch(handshakeAge: Duration.zero),
      ),
      setRoute: (_, _) {},
      stamp: (_) => '',
    );
    container = ProviderContainer();
  });

  tearDown(() async {
    container.dispose();
    await directory.delete(recursive: true);
  });

  test('per-source choices round-trip and drop unknown values', () async {
    final notifier = container.read(sourceExitGlitchProvider.notifier);
    expect(await container.read(sourceExitGlitchProvider.future), isEmpty);
    await notifier.set(7, exitAssistantGlitch);
    await notifier.set(9, exitNodeGlitch('집'));
    expect(jsonDecode(await choices().readAsString()), {
      '7': 'assistant',
      '9': 'node:집',
    });
    expect(SourceExitGlitch.current, {7: 'assistant', 9: 'node:집'});
    expect(container.read(sourceExitGlitchProvider).value, {
      7: 'assistant',
      9: 'node:집',
    });
    await notifier.set(7, null);
    expect(SourceExitGlitch.current, {9: 'node:집'});
    expect(() => notifier.set(7, 'direct'), throwsFormatException);
    await choices().writeAsString(
      jsonEncode({
        '1': 'assistant',
        '2': 'none',
        'x': 'assistant',
        '3': 'node:',
      }),
    );
    await sourceExitFileGlitch.reload();
    expect(SourceExitGlitch.current, {1: 'assistant'});
    await notifier.replace({4: 'node:a', 5: 'bogus'});
    expect(SourceExitGlitch.current, {4: 'node:a'});
  });

  test('extension-server sources never get an exit', () {
    final js = Source(id: 1)
      ..sourceCodeLanguage = SourceCodeLanguage.javascript;
    final mihon = Source(id: 2)..sourceCodeLanguage = SourceCodeLanguage.mihon;
    sourceExitFileGlitch.current = {1: 'assistant', 2: 'assistant'};
    expect(exitSupportedGlitch(js), isTrue);
    expect(exitSupportedGlitch(mihon), isFalse);
    expect(exitForSourceGlitch(js), 'assistant');
    expect(exitForSourceGlitch(mihon), isNull);
    expect(exitForSourceGlitch(null), isNull);
    expect(exitMarkerGlitch(js), {exitHeaderGlitch: 'assistant'});
    expect(exitMarkerGlitch(mihon), isEmpty);
    expect(exitMarkerForIdGlitch(1), {exitHeaderGlitch: 'assistant'});
    expect(exitMarkerForIdGlitch(3), isEmpty);
    expect(exitMarkerForIdGlitch(null), isEmpty);
  });

  test('extension results carry the exit of their source', () {
    final videos = [
      Video('u', 'q', 'o', headers: {'Referer': 'r'}),
    ];
    final pages = [PageUrl('p')];
    expect(stampExitResultGlitch(videos, null).single.headers, {
      'Referer': 'r',
    });
    stampExitResultGlitch(videos, 'node:a');
    stampExitResultGlitch(pages, 'node:a');
    expect(ExitRouteGlitch.of(videos.single.headers), 'node:a');
    expect(videos.single.headers!['Referer'], 'r');
    expect(ExitRouteGlitch.of(pages.single.headers), 'node:a');
    expect(
      ExitRouteGlitch.of(
        stampExitResultGlitch(<String, String>{'A': 'b'}, 'assistant'),
      ),
      'assistant',
    );
    expect(stampExitResultGlitch('html', 'assistant'), 'html');
  });

  test('nodes keep names in a file and configs in secure storage', () async {
    final notifier = container.read(exitNodesGlitchProvider.notifier);
    await container.read(exitNodesGlitchProvider.future);
    final home = await notifier.add(' 집 ', 'PrivateKey = one');
    final work = await notifier.add('work', 'PrivateKey = two');
    expect(home.name, '집');
    expect(home.exit, 'node:집');
    expect(await nodes().readAsString(), isNot(contains('PrivateKey')));
    expect(await notifier.config(home.id), 'PrivateKey = one');
    expect(await exitConfigGlitch('node:work'), 'PrivateKey = two');
    await expectLater(notifier.add('work', 'x'), throwsFormatException);
    await expectLater(notifier.add('  ', 'x'), throwsFormatException);
    await exitNodesFileGlitch.reload();
    expect(exitNodesFileGlitch.current.map((node) => node.name), ['집', 'work']);

    final manager = ExitTunnelsGlitch.instance;
    await manager.portFor('node:집');
    await manager.portFor('node:work');
    await notifier.edit(home.id, config: 'PrivateKey = three');
    expect(stopped, [1]);
    expect(await notifier.config(home.id), 'PrivateKey = three');
    await notifier.edit(work.id, name: 'office');
    expect(stopped, [1, 2]);
    await expectLater(
      exitConfigGlitch('node:work'),
      throwsA(
        isA<ExitUnavailableGlitch>().having(
          (e) => e.reason,
          'reason',
          contains('not registered on this device'),
        ),
      ),
    );
    expect(await exitConfigGlitch('node:office'), 'PrivateKey = two');
    await manager.portFor('node:office');
    await notifier.remove(work.id);
    expect(stopped, [1, 2, 3]);
    expect(secrets.keys, [ExitSecretsGlitch.node(home.id)]);
    expect(container.read(exitNodesGlitchProvider).value!.single.name, '집');
    await expectLater(
      exitConfigGlitch('bogus'),
      throwsA(isA<ExitUnavailableGlitch>()),
    );
  });

  test('a choice that is no longer used stops its tunnel', () async {
    final notifier = container.read(sourceExitGlitchProvider.notifier);
    await container.read(sourceExitGlitchProvider.future);
    await container.read(exitNodesGlitchProvider.notifier).add('a', 'config');
    await notifier.set(1, 'node:a');
    await notifier.set(2, 'node:a');
    await ExitTunnelsGlitch.instance.portFor('node:a');
    await notifier.set(1, null);
    expect(stopped, isEmpty);
    await notifier.set(2, null);
    expect(stopped, [1]);
  });

  test('renaming a node rewrites the choices that used its name', () async {
    final nodes = container.read(exitNodesGlitchProvider.notifier);
    final choices = container.read(sourceExitGlitchProvider.notifier);
    final home = await nodes.add('home', 'config');
    await nodes.add('work', 'config');
    await choices.set(1, home.exit);
    await choices.set(2, exitNodeGlitch('work'));
    await choices.set(3, exitAssistantGlitch);
    await choices.set(4, home.exit);
    await nodes.edit(home.id, name: 'tokyo');
    const renamed = {
      1: 'node:tokyo',
      2: 'node:work',
      3: 'assistant',
      4: 'node:tokyo',
    };
    expect(SourceExitGlitch.current, renamed);
    expect(container.read(sourceExitGlitchProvider).value, renamed);
    await sourceExitFileGlitch.reload();
    expect(SourceExitGlitch.current, renamed);
    expect(exitNodesFileGlitch.current.first.name, 'tokyo');
    await expectLater(nodes.edit(home.id, name: 'work'), throwsFormatException);
    expect(SourceExitGlitch.current, renamed);
  });
}
