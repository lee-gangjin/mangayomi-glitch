import 'dart:io';
import 'dart:isolate';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/glitch/services/http/sni_fragment_glitch.dart';
import 'package:mangayomi/services/http/doh/doh_providers.dart';

void main() {
  test('a pinned request leaves by the family the web view gets', () async {
    final dns = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    dns.listen((request) async {
      request.response.write(
        '{"Status":0,"Answer":[{"type":1,"TTL":300,"data":"127.0.0.1"}]}',
      );
      await request.response.close();
    });
    final v4 = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final v6 = await ServerSocket.bind(
      InternetAddress.loopbackIPv6,
      v4.port,
      v6Only: true,
    );
    final reached = <String>[];
    v4.listen((socket) {
      reached.add('4');
      socket.destroy();
    });
    v6.listen((socket) {
      reached.add('6');
      socket.destroy();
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
    addTearDown(() async {
      isolate.kill(priority: Isolate.immediate);
      ready.close();
      await dns.close(force: true);
      await v4.close();
      await v6.close();
    });
    final started = await ready.first as List;
    Future<String> connect(String pins) async {
      final socket = await Socket.connect(
        InternetAddress.loopbackIPv4,
        started[0] as int,
      );
      addTearDown(socket.destroy);
      socket.write('CONNECT site.example:${v4.port} HTTP/1.1\r\n$pins\r\n');
      return String.fromCharCodes(await socket.first);
    }

    Future<Object?> route() async {
      final reply = ReceivePort();
      (started[1] as SendPort).send(['route', 'site.example', reply.sendPort]);
      return reply.first;
    }

    expect(await route(), '00');
    expect(
      await connect('x-glitch-pin: ::1,127.0.0.1\r\n'),
      startsWith('HTTP/1.1 200'),
    );
    expect(await route(), '04');
    // Never an address the request did not allow, whatever the web view gets.
    await connect('x-glitch-pin: ::1\r\n');
    expect(await route(), '06');
    await connect('');
    expect(await route(), '46');
    expect(await connect('x-glitch-pin: ::1,bad\r\n'), contains('502'));
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(reached, ['4', '6', '4']);
  });
}
