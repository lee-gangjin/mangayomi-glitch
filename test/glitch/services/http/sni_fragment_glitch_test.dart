import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/widgets.dart' show AppLifecycleState;
import 'package:mangayomi/glitch/services/http/certificate_policy_glitch.dart';
import 'package:mangayomi/glitch/services/http/extension_client_glitch.dart';
import 'package:mangayomi/glitch/services/http/media_request_glitch.dart';
import 'package:mangayomi/glitch/services/http/sni_fragment_glitch.dart';

Uint8List clientHello(String host, {int padExtensions = 0}) {
  final name = host.codeUnits;
  final sni = <int>[
    0x00,
    0x00,
    ...u16(name.length + 5),
    ...u16(name.length + 3),
    0x00,
    ...u16(name.length),
    ...name,
  ];
  final pad = padExtensions > 0
      ? [0x00, 0x15, ...u16(padExtensions), ...List.filled(padExtensions, 0)]
      : <int>[];
  final extensions = [...sni, ...pad];
  final body = <int>[
    0x03,
    0x03,
    ...List.filled(32, 0xAB),
    0x00,
    0x00,
    0x02,
    0x13,
    0x01,
    0x01,
    0x00,
    ...u16(extensions.length),
    ...extensions,
  ];
  final handshake = [0x01, ...u24(body.length), ...body];
  return Uint8List.fromList([
    0x16,
    0x03,
    0x01,
    ...u16(handshake.length),
    ...handshake,
  ]);
}

List<int> u16(int v) => [(v >> 8) & 0xff, v & 0xff];
List<int> u24(int v) => [(v >> 16) & 0xff, (v >> 8) & 0xff, v & 0xff];

Uint8List payloadOf(List<Uint8List> records) =>
    Uint8List.fromList([for (final r in records) ...r.sublist(5)]);

void main() {
  test('simultaneous APK requests keep separate proxy settings', () async {
    final values = await Future.wait([
      for (final enabled in [false, true, false])
        GlitchSniProxy.withManagedSni(enabled, () async {
          await Future<void>.delayed(Duration.zero);
          return GlitchSniProxy.managedForRequest;
        }),
    ]);
    expect(values, [false, true, false]);
    expect(GlitchSniProxy.managedForRequest, isFalse);
  });

  group('ClientHello splitting', () {
    test('finds the SNI host name', () {
      final rec = clientHello('manga.example.org');
      final range = glitchFindSniRange(rec.sublist(5));
      expect(range, isNotNull);
      final (off, len) = range!;
      expect(
        String.fromCharCodes(rec.sublist(5 + off, 5 + off + len)),
        'manga.example.org',
      );
    });

    test('splits into valid records whose bodies concatenate back', () {
      final rec = clientHello('manga.example.org', padExtensions: 300);
      for (final parts in [2, 3, 5]) {
        final pieces = glitchSplitClientHello(rec, parts: parts);
        expect(
          pieces.length,
          greaterThanOrEqualTo(parts),
          reason: 'parts=$parts',
        );
        for (final p in pieces) {
          expect(p[0], 0x16);
          expect(p[1], 0x03);
          expect(p[2], 0x01);
          expect((p[3] << 8) | p[4], p.length - 5);
        }
        expect(payloadOf(pieces), rec.sublist(5));
      }
    });

    test('no single record contains the whole host name', () {
      final rec = clientHello('blocked-site.example', padExtensions: 100);
      final pieces = glitchSplitClientHello(rec, parts: 3);
      final host = 'blocked-site.example'.codeUnits;
      for (final p in pieces) {
        expect(
          String.fromCharCodes(p).contains(String.fromCharCodes(host)),
          isFalse,
        );
      }
    });

    test(
      'falls back to even cuts without SNI and leaves non-handshake alone',
      () {
        final noSni = Uint8List.fromList([
          0x16,
          0x03,
          0x01,
          0x00,
          0x08,
          1,
          2,
          3,
          4,
          5,
          6,
          7,
          8,
        ]);
        final pieces = glitchSplitClientHello(noSni, parts: 2);
        expect(pieces.length, 2);
        expect(payloadOf(pieces), noSni.sublist(5));
        final appData = Uint8List.fromList([
          0x17,
          0x03,
          0x03,
          0x00,
          0x02,
          9,
          9,
        ]);
        expect(glitchSplitClientHello(appData), [appData]);
        final truncated = Uint8List.fromList([0x16, 0x03, 0x01, 0x00, 0x08, 1]);
        expect(glitchSplitClientHello(truncated), [truncated]);
      },
    );
  });

  group('CONNECT parsing', () {
    test('host:port forms', () {
      expect(glitchParseConnect('CONNECT example.com:443 HTTP/1.1'), (
        'example.com',
        443,
      ));
      expect(glitchParseConnect('connect [2001:db8::1]:8443 HTTP/1.1'), (
        '2001:db8::1',
        8443,
      ));
      expect(glitchParseConnect('GET http://example.com/ HTTP/1.1'), isNull);
      expect(glitchParseConnect('CONNECT example.com HTTP/1.1'), isNull);
      expect(glitchParseConnect('CONNECT example.com:99999 HTTP/1.1'), isNull);
    });
  });

  test(
    'resume replaces stale tunnels and preserves disabled settings',
    () async {
      const enabled = SniFragmentConfig(enabled: true);
      const dns = SniProxyDns();
      addTearDown(
        () => GlitchSniProxy.apply(enabled.copyWith(enabled: false), dns),
      );
      await GlitchSniProxy.apply(enabled, dns);
      final old = await Socket.connect(
        InternetAddress.loopbackIPv4,
        glitchSniProxyPort,
      );
      addTearDown(() => old.close());
      final disconnected = old.fold<List<int>>(
        [],
        (all, bytes) => all..addAll(bytes),
      );
      await GlitchSniProxy.onLifecycleState(AppLifecycleState.inactive);
      await GlitchSniProxy.onLifecycleState(AppLifecycleState.resumed);
      old.write('GET / HTTP/1.1\r\n\r\n');
      expect(
        String.fromCharCodes(
          await disconnected.timeout(const Duration(seconds: 3)),
        ),
        startsWith('HTTP/1.1 405'),
      );

      final stale = await Socket.connect(
        InternetAddress.loopbackIPv4,
        glitchSniProxyPort,
      );
      addTearDown(() => stale.close());
      final closed = stale.drain<void>();
      await GlitchSniProxy.onLifecycleState(AppLifecycleState.paused);
      await GlitchSniProxy.onLifecycleState(AppLifecycleState.resumed);
      await closed.timeout(const Duration(seconds: 3));
      final current = await Socket.connect(
        InternetAddress.loopbackIPv4,
        glitchSniProxyPort,
      );
      addTearDown(() => current.close());
      current.write('GET / HTTP/1.1\r\n\r\n');
      final reply = await current.fold<List<int>>(
        [],
        (all, bytes) => all..addAll(bytes),
      );
      expect(String.fromCharCodes(reply), startsWith('HTTP/1.1 405'));

      await GlitchSniProxy.onLifecycleState(AppLifecycleState.paused);
      final resume = GlitchSniProxy.onLifecycleState(AppLifecycleState.resumed);
      final disable = GlitchSniProxy.apply(
        enabled.copyWith(enabled: false),
        dns,
      );
      await Future.wait([resume, disable]);
      expect(GlitchSniProxy.port, isNull);
      await GlitchSniProxy.onLifecycleState(AppLifecycleState.paused);
      await GlitchSniProxy.onLifecycleState(AppLifecycleState.resumed);
      expect(GlitchSniProxy.port, isNull);
    },
  );

  test(
    'SNI tunnels are reused only under the same certificate policy',
    () async {
      const pem = 'test/glitch/services/http/fixtures/tls_glitch.pem';
      final server = await HttpServer.bindSecure(
        InternetAddress.loopbackIPv6,
        0,
        SecurityContext()
          ..useCertificateChain(pem)
          ..usePrivateKey(pem),
      );
      addTearDown(() => server.close(force: true));
      final ports = <int>[];
      server.listen((request) {
        ports.add(request.connectionInfo!.remotePort);
        request.response.close();
      }, onError: (Object _) {});
      const dns = SniProxyDns();
      addTearDown(() => GlitchSniProxy.apply(const SniFragmentConfig(), dns));
      await GlitchSniProxy.apply(const SniFragmentConfig(enabled: true), dns);
      expect(GlitchSniProxy.managedPort, glitchSniProxyPort);
      final client = ExtensionClientGlitch();
      addTearDown(client.close);
      final uri = Uri.parse('https://[::1]:${server.port}/');
      addTearDown(() => GlitchCertificatePolicy.configure(false));
      GlitchCertificatePolicy.configure(true);
      await client.get(uri);
      await client.get(uri);
      expect(ports, hasLength(2));
      expect(ports.last, ports.first);
      expect(await GlitchSniProxy.route(uri.host), '60');
      GlitchCertificatePolicy.configure(false);
      await expectLater(client.get(uri), throwsA(isA<HandshakeException>()));
      await expectLater(
        client.get(uri.replace(scheme: 'ftp')),
        throwsArgumentError,
      );
      expect(ports, hasLength(2));
    },
  );

  group('proxy isolate', () {
    test('can be stopped and started again on the same port', () async {
      final probe = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final port = probe.port;
      await probe.close();
      for (var round = 0; round < 3; round++) {
        final ready = ReceivePort();
        final iso = await Isolate.spawn<List<Object?>>(glitchSniProxyMain, [
          ready.sendPort,
          const SniFragmentConfig(enabled: true).toJson(),
          const SniProxyDns().toMap(),
          port,
        ]);
        final first = await ready.first.timeout(const Duration(seconds: 5));
        expect(first, isA<List>(), reason: 'round $round: $first');
        final control = (first as List)[1] as SendPort;
        final ack = ReceivePort();
        control.send(['stop', ack.sendPort]);
        expect(await ack.first.timeout(const Duration(seconds: 2)), 'stopped');
        ack.close();
        ready.close();
        iso.kill(priority: Isolate.immediate);
      }
    });

    test('a managed tunnel uses the supplied address and fails closed for a bad pin', () async {
      addTearDown(GlitchSniProxy.stop);
      await GlitchSniProxy.apply(
        const SniFragmentConfig(enabled: true),
        const SniProxyDns(),
      );
      const pem = 'test/glitch/services/http/fixtures/tls_glitch.pem';
      final secure = await HttpServer.bindSecure(
        InternetAddress.loopbackIPv4,
        0,
        SecurityContext()
          ..useCertificateChain(pem)
          ..usePrivateKey(pem),
      );
      addTearDown(() => secure.close(force: true));
      secure.listen((request) {
        request.response.write('ok');
        request.response.close();
      }, onError: (Object _) {});
      final proxy = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(proxy.close);
      String? asked;
      proxy.listen((socket) async {
        final upstream = await Socket.connect(
          InternetAddress.loopbackIPv4,
          secure.port,
        );
        socket.listen(
          (bytes) {
            if (asked == null) {
              asked = String.fromCharCodes(bytes);
              socket.write('HTTP/1.1 200 Connection Established\r\n\r\n');
            } else {
              upstream.add(bytes);
            }
          },
          onDone: upstream.destroy,
          onError: (_) => upstream.destroy(),
        );
        upstream.listen(
          socket.add,
          onDone: socket.destroy,
          onError: (_) => socket.destroy(),
        );
      });
      final dialled = <(InternetAddress, int)>[];
      final media = MediaRequestGlitch(
        lookup: (_) async => [InternetAddress('8.8.8.8')],
        connect: (address, port) {
          dialled.add((address, port));
          return Socket.startConnect(InternetAddress.loopbackIPv4, proxy.port);
        },
      );
      addTearDown(media.close);
      GlitchCertificatePolicy.configure(true);
      addTearDown(() => GlitchCertificatePolicy.configure(false));
      final response = await media.get(
        Uri.parse('https://media.example/a'),
        const {},
      );
      expect(await response.stream.bytesToString(), 'ok');
      GlitchCertificatePolicy.configure(false);
      expect(dialled, [(InternetAddress.loopbackIPv4, glitchSniProxyPort)]);
      expect(
        asked,
        'CONNECT media.example:443 HTTP/1.1\r\nX-Glitch-Pin: 8.8.8.8\r\n\r\n',
      );
      final origin = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(origin.close);
      final arrival = origin.first;
      Future<String> connect(String host, String pin) async {
        final c = await Socket.connect(
          InternetAddress.loopbackIPv4,
          GlitchSniProxy.managedPort!,
        );
        addTearDown(c.destroy);
        c.write(
          'CONNECT $host:${origin.port} HTTP/1.1\r\nX-Glitch-Pin: $pin\r\n\r\n',
        );
        await c.flush();
        return String.fromCharCodes(
          await c.first.timeout(const Duration(seconds: 3)),
        );
      }

      expect(await connect('127.0.0.1', 'invalid'), startsWith('HTTP/1.1 502'));
      expect(
        await connect('unresolved.invalid', '127.0.0.1'),
        startsWith('HTTP/1.1 200'),
      );
      (await arrival.timeout(const Duration(seconds: 3))).destroy();
      await GlitchSniProxy.stop();
      expect(GlitchSniProxy.managedPort, isNull);
    });

    test('forwards a plaintext request in origin form, one per connection', () async {
      final origin = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(origin.close);
      final asked = <String>[];
      origin.listen((s) {
        final got = BytesBuilder();
        s.listen((d) {
          got.add(d);
          final text = String.fromCharCodes(got.toBytes());
          if (!text.endsWith(text.startsWith('POST') ? 'q=a' : '\r\n\r\n')) {
            return;
          }
          asked.add(text);
          s.write(
            'HTTP/1.1 206 Partial Content\r\nContent-Length: 2\r\n\r\nok',
          );
          s.close();
        });
      });
      final ready = ReceivePort();
      final probe = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final proxyPort = probe.port;
      await probe.close();
      final iso = await Isolate.spawn<List<Object?>>(glitchSniProxyMain, [
        ready.sendPort,
        const SniFragmentConfig(enabled: true).toJson(),
        const SniProxyDns().toMap(),
        proxyPort,
      ]);
      addTearDown(() => iso.kill(priority: Isolate.immediate));
      final port =
          ((await ready.first.timeout(const Duration(seconds: 5))) as List)[0]
              as int;
      ready.close();
      Future<String> send(String request) async {
        final c = await Socket.connect(InternetAddress.loopbackIPv4, port);
        addTearDown(c.destroy);
        c.write(request);
        await c.flush();
        final bytes = await c
            .fold<List<int>>([], (all, d) => all..addAll(d))
            .timeout(const Duration(seconds: 5));
        return String.fromCharCodes(bytes);
      }

      final there = 'http://127.0.0.1:${origin.port}';
      expect(
        await send(
          'GET $there/a/b.ts?c=http://x/ HTTP/1.1\r\nHost: 127.0.0.1\r\n'
          'Range: bytes=0-1\r\nProxy-Connection: keep-alive\r\n'
          'Connection: keep-alive\r\nX-Glitch-Pin: 127.0.0.1\r\n\r\n',
        ),
        endsWith('\r\n\r\nok'),
      );
      expect(
        await send('POST $there HTTP/1.1\r\nContent-Length: 3\r\n\r\nq=a'),
        startsWith('HTTP/1.1 206'),
      );
      expect(asked, [
        'GET /a/b.ts?c=http://x/ HTTP/1.1\r\nHost: 127.0.0.1\r\nRange: bytes=0-1\r\nConnection: close\r\n\r\n',
        'POST / HTTP/1.1\r\nContent-Length: 3\r\nConnection: close\r\n\r\nq=a',
      ]);
      for (final refused in [
        'GET /a HTTP/1.1\r\n\r\n',
        'GET https://127.0.0.1/a HTTP/1.1\r\n\r\n',
        'GET http://u:p@127.0.0.1:${origin.port}/a HTTP/1.1\r\n\r\n',
      ]) {
        expect(
          await send(refused),
          startsWith('HTTP/1.1 405'),
          reason: refused,
        );
      }
      expect(glitchParsePlain('GET http://[::1]:81?x=1 HTTP/1.0')!.$1, '::1');
      expect(glitchParsePlain('GET http://a.test?x=/1 HTTP/1.0'), (
        'a.test',
        80,
        'GET /?x=/1 HTTP/1.0\r\nConnection: close\r\n\r\n',
      ));
    });

    test('tunnels a CONNECT and fragments the first TLS record', () async {
      final origin = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final received = BytesBuilder();
      final gotHello = Completer<void>();
      final writes = <int>[];
      var replyScheduled = false;
      origin.listen((s) {
        s.listen((d) {
          received.add(d);
          writes.add(d.length);
          if (received.length >= clientHello('x').length && !replyScheduled) {
            replyScheduled = true;
            Future.delayed(const Duration(milliseconds: 60), () async {
              s.add([0x15, 0x03, 0x03, 0x00, 0x02, 0x01, 0x00]);
              await s.flush();
              gotHello.complete();
            });
          }
        });
      });

      final ready = ReceivePort();
      final probe = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final proxyPort = probe.port;
      await probe.close();
      final iso = await Isolate.spawn<List<Object?>>(glitchSniProxyMain, [
        ready.sendPort,
        const SniFragmentConfig(
          enabled: true,
          fragments: 3,
          delayMs: 1,
        ).toJson(),
        const SniProxyDns().toMap(),
        proxyPort,
      ]);
      final first = await ready.first.timeout(const Duration(seconds: 5));
      expect(first, isA<List>());
      final port = (first as List)[0] as int;
      final control = first[1] as SendPort;

      final client = await Socket.connect(InternetAddress.loopbackIPv4, port);
      client.write(
        'CONNECT 127.0.0.1:${origin.port} HTTP/1.1\r\n'
        'Host: 127.0.0.1:${origin.port}\r\n\r\n',
      );
      await client.flush();
      final fromProxy = StreamIterator(client);
      final response = BytesBuilder();
      while (true) {
        expect(await fromProxy.moveNext(), isTrue);
        response.add(fromProxy.current);
        if (String.fromCharCodes(response.toBytes()).contains('\r\n\r\n')) {
          break;
        }
      }
      expect(
        String.fromCharCodes(response.toBytes()),
        startsWith('HTTP/1.1 200'),
      );

      final hello = clientHello('blocked-site.example', padExtensions: 200);
      client.add(hello);
      await client.flush();
      await gotHello.future.timeout(const Duration(seconds: 5));

      final got = received.toBytes();
      final records = <Uint8List>[];
      var i = 0;
      while (i + 5 <= got.length) {
        final len = (got[i + 3] << 8) | got[i + 4];
        records.add(got.sublist(i, i + 5 + len));
        i += 5 + len;
      }
      expect(records.length, greaterThanOrEqualTo(3));
      expect(payloadOf(records), hello.sublist(5));

      expect(await fromProxy.moveNext(), isTrue);
      expect(fromProxy.current.first, 0x15);

      await fromProxy.cancel();
      client.destroy();
      control.send('stop');
      iso.kill(priority: Isolate.immediate);
      await origin.close();
      ready.close();
    });
  });

  test(
    'a fresh install turns fragmentation on once and keeps a saved choice',
    () async {
      final temp = await Directory.systemTemp.createTemp('glitch-sni');
      addTearDown(() => temp.delete(recursive: true));
      final previous = GlitchSniProxy.supportDirectory;
      GlitchSniProxy.supportDirectory = () async => temp;
      addTearDown(() {
        GlitchSniProxy.supportDirectory = previous;
        return GlitchSniProxy.apply(
          SniFragmentConfig.defaults,
          const SniProxyDns(),
        );
      });
      final store = SniFragmentConfigStore(() async => temp);
      await GlitchSniProxy.initFromStore(fresh: true);
      expect((await store.load()).enabled, isTrue);
      expect(GlitchSniProxy.lastConfig?.enabled, isTrue);
      await store.save(SniFragmentConfig.defaults);
      await GlitchSniProxy.initFromStore(fresh: true);
      expect((await store.load()).enabled, isFalse);
      await File('${temp.path}/${SniFragmentConfigStore.fileName}').delete();
      await GlitchSniProxy.initFromStore(fresh: false);
      expect(await store.saved(), isFalse);
      expect(GlitchSniProxy.lastConfig?.enabled, isFalse);
    },
  );
}
