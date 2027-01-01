import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/services/wireguard/exit_route_glitch.dart';
import 'package:mangayomi/services/wireguard/exit_tunnels_glitch.dart';
import 'package:mangayomi/services/wireguard/wireguard_tunnel_glitch.dart';

void main() {
  late List<String> started;
  late List<int> stopped;
  late List<String> asked;
  late Map<String, int?> routes;
  late Set<int> silent;
  late Set<int> dead;
  late String stamp;
  late ExitTunnelsGlitch manager;
  late bool working;

  setUp(() {
    started = [];
    stopped = [];
    asked = [];
    routes = {};
    silent = {};
    dead = {};
    stamp = 'one';
    working = false;
    manager = ExitTunnelsGlitch(
      tunnels: WireguardTunnelsGlitch(
        startNative: (config) async {
          await Future<void>.delayed(Duration.zero);
          started.add(config);
          return (handle: started.length, port: 5000 + started.length);
        },
        stopNative: (handle) {
          stopped.add(handle);
          return true;
        },
        statusNative: (handle) => WireguardStatusGlitch(
          handshakeAge: silent.contains(handle) ? null : Duration.zero,
          rxBytes: handle,
          error: dead.contains(handle) ? 'udp send: broken' : null,
        ),
      ),
      config: (exit) async {
        asked.add(exit);
        return 'config of $exit';
      },
      stamp: (exit) => exit == exitAssistantGlitch ? stamp : '',
      setRoute: (exit, port) => routes[exit] = port,
      answers: (port) async => port != 5002,
      handshakeTimeout: const Duration(milliseconds: 150),
      backgroundWork: () => working,
    );
  });

  test(
    'a tunnel starts once on first use and then answers synchronously',
    () async {
      expect(manager.runningPort('node:a'), isNull);
      expect(manager.status('node:a'), isNull);
      final ports = await Future.wait([
        manager.portFor('node:a'),
        manager.portFor('node:a'),
      ]);
      expect(ports, [5001, 5001]);
      expect(started, ['config of node:a']);
      expect(manager.runningPort('node:a'), 5001);
      expect(await manager.portFor('node:a'), 5001);
      expect(started, hasLength(1));
      expect(routes, {'node:a': 5001});
      expect(manager.status('node:a')!.rxBytes, 1);
    },
  );

  test('unreferenced and stopped tunnels are closed and unrouted', () async {
    await manager.portFor('node:a');
    await manager.portFor('node:b');
    manager.retain({'node:b', 'node:c'});
    expect(stopped, [1]);
    expect(routes, {'node:a': null, 'node:b': 5002});
    expect(manager.running, {'node:b'});
    manager.stop('node:b');
    manager.stop('node:b');
    expect(stopped, [1, 2]);
    expect(await manager.portFor('node:a'), 5003);
  });

  test('a changed Assistant address restarts its tunnel', () async {
    expect(await manager.portFor(exitAssistantGlitch), 5001);
    stamp = 'two';
    expect(manager.runningPort(exitAssistantGlitch), isNull);
    expect(await manager.portFor(exitAssistantGlitch), 5002);
    expect(stopped, [1]);
    expect(asked, [exitAssistantGlitch, exitAssistantGlitch]);
    expect(routes[exitAssistantGlitch], 5002);
  });

  test(
    'a silent Assistant peer is registered once more, then reported',
    () async {
      silent = {1};
      expect(await manager.portFor(exitAssistantGlitch), 5002);
      expect(asked, hasLength(2));
      expect(stopped, [1]);
      manager.stop(exitAssistantGlitch);
      silent = {3, 4};
      await expectLater(
        manager.portFor(exitAssistantGlitch),
        throwsA(
          isA<ExitUnavailableGlitch>().having(
            (e) => e.reason,
            'reason',
            contains('handshake'),
          ),
        ),
      );
      expect(asked, hasLength(4));
      expect(manager.running, isEmpty);
      expect(routes[exitAssistantGlitch], isNull);
    },
  );

  test('a silent node is not retried', () async {
    silent = {1};
    await expectLater(
      manager.portFor('node:a'),
      throwsA(isA<ExitUnavailableGlitch>()),
    );
    expect(started, hasLength(1));
    expect(stopped, [1]);
    expect(await manager.portFor('node:a'), 5002);
  });

  test('tunnels that died in the background are dropped on resume', () async {
    working = true;
    await manager.portFor('node:a');
    await manager.portFor('node:b');
    await manager.portFor('node:c');
    await manager.onLifecycleState(AppLifecycleState.resumed);
    expect(stopped, isEmpty);
    dead = {3};
    await manager.onLifecycleState(AppLifecycleState.paused);
    await manager.onLifecycleState(AppLifecycleState.resumed);
    expect(stopped, [2, 3]);
    expect(manager.running, {'node:a'});
    expect(await manager.portFor('node:b'), 5004);
    dead = {1};
    expect(manager.runningPort('node:a'), isNull);
    expect(await manager.portFor('node:a'), 5005);
    expect(stopped, [2, 3, 1]);
  });

  test('tunnels close when the app is hidden and return on resume', () async {
    await manager.portFor('node:a');
    await manager.portFor('node:b');
    await manager.onLifecycleState(AppLifecycleState.inactive);
    expect(stopped, isEmpty);
    await manager.onLifecycleState(AppLifecycleState.hidden);
    expect(stopped, [1, 2]);
    expect(manager.running, isEmpty);
    expect(routes, {'node:a': null, 'node:b': null});
    await manager.onLifecycleState(AppLifecycleState.resumed);
    expect(manager.running, {'node:a', 'node:b'});
    expect(started, hasLength(4));
  });

  test('background work keeps the tunnels open', () async {
    working = true;
    await manager.portFor('node:a');
    await manager.onLifecycleState(AppLifecycleState.paused);
    expect(stopped, isEmpty);
    await manager.onLifecycleState(AppLifecycleState.resumed);
    expect(manager.running, {'node:a'});
    expect(started, hasLength(1));
  });

  test('a changed assistant address stops only the assistant tunnel', () async {
    await manager.portFor(exitAssistantGlitch);
    await manager.portFor('node:a');
    manager.stopStale();
    expect(stopped, isEmpty);
    stamp = 'two';
    manager.stopStale();
    expect(stopped, [1]);
    expect(manager.running, {'node:a'});
    expect(routes[exitAssistantGlitch], isNull);
  });
}
