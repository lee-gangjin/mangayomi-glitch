import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/services/http/sni_fragment_glitch.dart';
import 'package:mangayomi/services/http/doh/doh_providers.dart';

void main() {
  test('six parallel video tunnels share one pending DNS lookup', () async {
    final dns = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final origin = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final originSockets = <Socket>[];
    origin.listen(originSockets.add);
    final release = Completer<void>(), firstLookup = Completer<void>();
    var lookups = 0;
    dns.listen((request) async {
      lookups++;
      if (!firstLookup.isCompleted) firstLookup.complete();
      await release.future;
      request.response.write(
        '{"Status":0,"Answer":[{"type":1,"TTL":300,"data":"127.0.0.1"}]}',
      );
      await request.response.close();
    });
    final ready = ReceivePort();
    final isolate = await Isolate.spawn<List<Object?>>(glitchSniProxyMain, [
      ready.sendPort,
      const SniFragmentConfig(enabled: true).toJson(),
      SniProxyDns(
        dohProviderId: DoHProviders.customId,
        customDohUrl: 'http://127.0.0.1:${dns.port}/dns-query',
      ).toMap(),
      0,
    ]);
    final started = await ready.first as List;
    final sockets = <Socket>[];
    addTearDown(() async {
      if (!release.isCompleted) release.complete();
      for (final socket in sockets) {
        socket.destroy();
      }
      for (final socket in originSockets) {
        socket.destroy();
      }
      isolate.kill(priority: Isolate.immediate);
      ready.close();
      await dns.close(force: true);
      await origin.close();
    });
    final replies = <Future<String>>[];
    for (var i = 0; i < 6; i++) {
      final socket = await Socket.connect(
        InternetAddress.loopbackIPv4,
        started[0] as int,
      );
      sockets.add(socket);
      replies.add(socket.first.then(String.fromCharCodes));
      socket.write('CONNECT video.example:${origin.port} HTTP/1.1\r\n\r\n');
      await socket.flush();
    }
    await firstLookup.future.timeout(const Duration(seconds: 5));
    await Future<void>.delayed(const Duration(milliseconds: 100));
    release.complete();
    for (final reply in await Future.wait(
      replies,
    ).timeout(const Duration(seconds: 5))) {
      expect(reply, startsWith('HTTP/1.1 200'));
    }
    expect(lookups, 1);
  });
}
