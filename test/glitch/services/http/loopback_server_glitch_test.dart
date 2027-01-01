import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/services/http/loopback_server_glitch.dart';

void main() {
  late LoopbackServerGlitch bridge;
  final servers = <HttpServer>[];
  var binds = 0;
  setUp(() {
    binds = 0;
    servers.clear();
    bridge = LoopbackServerGlitch(
      (request) {
        request.response.write('webview-result');
        unawaited(request.response.close());
      },
      bind: (address, port) async {
        binds++;
        final server = await HttpServer.bind(address, port);
        servers.add(server);
        return server;
      },
    );
  });
  tearDown(() async {
    await bridge.close();
    for (final server in servers) {
      await server.close(force: true);
    }
  });

  Future<String> call(int port) async {
    final client = HttpClient()..findProxy = (_) => 'DIRECT';
    try {
      final request = await client.postUrl(
        Uri.http('127.0.0.1:$port', '/evaluateJavascriptViaWebview'),
      );
      final response = await request.close();
      return String.fromCharCodes(
        await response.fold<List<int>>([], (a, b) => a..addAll(b)),
      );
    } finally {
      client.close(force: true);
    }
  }

  test(
    'concurrent startup and healthy checks share one IPv4 listener',
    () async {
      final ports = await Future.wait(
        List.generate(12, (_) => bridge.ensure()),
      );
      expect(ports.toSet(), hasLength(1));
      expect(binds, 1);
      expect(await call(ports.first), 'webview-result');
      expect(await bridge.ensure(), ports.first);
      expect(binds, 1);
    },
  );

  test(
    'closed socket is recovered before dispatch, preserving its port',
    () async {
      final port = await bridge.ensure();
      await servers.single.close(force: true);
      await expectLater(call(port), throwsA(isA<SocketException>()));
      expect(await bridge.ensure(), port);
      expect(await call(port), 'webview-result');
      expect(binds, 2);
    },
  );

  test(
    'occupied old port is replaced and the new endpoint is returned',
    () async {
      final port = await bridge.ensure();
      await servers.single.close(force: true);
      final other = await HttpServer.bind(InternetAddress.loopbackIPv4, port);
      try {
        final replacement = await bridge.ensure();
        expect(replacement, isNot(port));
        expect(await call(replacement), 'webview-result');
      } finally {
        await other.close(force: true);
      }
    },
  );

  test(
    'failed bind can retry and shutdown waits for pending startup',
    () async {
      await bridge.close();
      var fail = true;
      bridge = LoopbackServerGlitch(
        (_) {},
        bind: (address, port) async {
          if (fail) throw const SocketException('unavailable');
          return HttpServer.bind(address, port);
        },
      );
      await expectLater(bridge.ensure(), throwsA(isA<SocketException>()));
      fail = false;
      final starting = bridge.ensure();
      final closing = bridge.close();
      expect(await starting, greaterThan(0));
      await closing;
      expect(bridge.port, 0);
    },
  );
}
