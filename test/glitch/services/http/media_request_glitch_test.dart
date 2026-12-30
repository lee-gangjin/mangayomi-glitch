import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/glitch/services/http/certificate_policy_glitch.dart';
import 'package:mangayomi/glitch/services/http/media_request_glitch.dart';
import 'package:mangayomi/glitch/services/http/sni_fragment_glitch.dart';
import 'package:mangayomi/glitch/services/wireguard/exit_route_glitch.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = null;
  setUpAll(
    () => GlitchSniProxy.apply(const SniFragmentConfig(), const SniProxyDns()),
  );
  test(
    'a real https address answers; another name on the same server is refused',
    () async {
      for (final sni in [false, true]) {
        await GlitchSniProxy.apply(
          SniFragmentConfig(enabled: sni),
          const SniProxyDns(),
        );
        final client = MediaRequestGlitch();
        final response = await client.get(
          Uri.parse('https://example.com/'),
          const {},
        );
        expect(response.statusCode, 200);
        expect(await response.stream.bytesToString(), contains('<html'));
        client.close();
        final peers = await InternetAddress.lookup('example.com');
        final other = MediaRequestGlitch(lookup: (_) async => peers);
        await expectLater(
          other.get(Uri.parse('https://wrong-name.invalid/'), const {}),
          throwsFormatException,
        );
        other.close();
      }
      await GlitchSniProxy.apply(
        const SniFragmentConfig(),
        const SniProxyDns(),
      );
    },
    skip: Platform.environment['GLITCH_LIVE_HTTPS'] == null
        ? 'Set GLITCH_LIVE_HTTPS to reach example.com'
        : false,
    timeout: const Timeout(Duration(minutes: 2)),
  );
  test('requests to one origin share its checked connection', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      request.response.write(request.uri.path);
      await request.response.close();
    });
    var lookups = 0, dials = 0;
    final client = MediaRequestGlitch(
      lookup: (_) async {
        lookups++;
        return [InternetAddress('8.8.8.8')];
      },
      connect: (_, _) {
        dials++;
        return Socket.startConnect(InternetAddress.loopbackIPv4, server.port);
      },
    );
    addTearDown(client.close);
    for (final path in ['/a', '/b', '/c']) {
      final response = await client.get(
        Uri.parse('http://media.example$path'),
        const {},
      );
      expect(await response.stream.bytesToString(), path);
    }
    expect((lookups, dials), (1, 1));
    final other = await client.get(
      Uri.parse('http://other.example/d'),
      const {},
    );
    expect(await other.stream.bytesToString(), '/d');
    expect((lookups, dials), (2, 2));
  });

  test('speaks TLS to an https origin and keeps certificate checks', () async {
    const pem = 'test/glitch/services/http/fixtures/tls_glitch.pem';
    final server = await HttpServer.bindSecure(
      InternetAddress.loopbackIPv4,
      0,
      SecurityContext()
        ..useCertificateChain(pem)
        ..usePrivateKey(pem),
    );
    addTearDown(() => server.close(force: true));
    server.listen((request) {
      request.response.write('ok');
      request.response.close();
    }, onError: (Object _) {});
    Future<String> read() async {
      final client = MediaRequestGlitch(
        lookup: (_) async => [InternetAddress('8.8.8.8')],
        connect: (_, _) =>
            Socket.startConnect(InternetAddress.loopbackIPv4, server.port),
      );
      addTearDown(client.close);
      final response = await client.get(
        Uri.parse('https://media.example/a'),
        const {},
      );
      return response.stream.bytesToString();
    }

    await expectLater(read(), throwsFormatException);
    addTearDown(() => GlitchCertificatePolicy.configure(false));
    GlitchCertificatePolicy.configure(true);
    expect(await read(), 'ok');
  });
  test('rejects local addresses, mapped IPv6, unsafe schemes and headers', () {
    for (final value in [
      'file:///etc/passwd',
      'data:text/plain,hi',
      'http://localhost/x',
      'http://127.0.0.1/x',
      'http://[::1]/x',
      'http://10.1.2.3/x',
      'http://169.254.169.254/x',
      'http://[::ffff:127.0.0.1]/x',
      'https://a:b@example.org/',
      'https://example.org/#secret',
    ]) {
      expect(() => mediaUriGlitch(value), throwsFormatException, reason: value);
    }
    for (final value in [
      '0.0.0.0',
      '100.64.0.1',
      '172.16.0.1',
      '192.168.1.1',
      '224.0.0.1',
      'fc00::1',
      'fe80::1',
      '2001:db8::1',
    ]) {
      expect(
        publicMediaAddressGlitch(InternetAddress(value)),
        isFalse,
        reason: value,
      );
    }
    expect(publicMediaAddressGlitch(InternetAddress('8.8.8.8')), isTrue);
    expect(publicMediaAddressGlitch(InternetAddress('192.2.1.1')), isTrue);
    expect(publicMediaAddressGlitch(InternetAddress('198.51.1.1')), isTrue);
    expect(publicMediaAddressGlitch(InternetAddress('192.0.2.1')), isFalse);
    expect(publicMediaAddressGlitch(InternetAddress('198.51.100.1')), isFalse);
    for (final headers in [
      {'Host': 'bad'},
      {'Cookie': 'a\r\nx:y'},
      {'Range': 'bytes=0-'},
      {'Authorization': 'a', 'authorization': 'b'},
    ]) {
      expect(() => mediaHeadersGlitch(headers), throwsFormatException);
    }
  });

  test(
    'pins public DNS results, scopes redirects, rejects private redirect DNS',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final received = <String, String?>{};
      server.listen((request) async {
        received[request.uri.path] = request.headers.value('authorization');
        if (request.uri.path == '/start') {
          request.response.statusCode = 302;
          request.response.headers.set('location', 'http://b.example/next');
        } else if (request.uri.path == '/private') {
          request.response.statusCode = 302;
          request.response.headers.set('location', 'http://private.example/no');
        } else if (request.uri.path == '/gzip') {
          request.response.headers.set('content-encoding', 'gzip');
          final bytes = gzip.encode([111, 107]);
          request.response.contentLength = bytes.length;
          request.response.add(bytes);
        } else {
          request.response.write('ok');
        }
        await request.response.close();
      });
      final connected = <String>[];
      final client = MediaRequestGlitch(
        lookup: (host) async => [
          InternetAddress(host == 'private.example' ? '127.0.0.1' : '8.8.8.8'),
        ],
        connect: (address, port) {
          connected.add(address.address);
          return Socket.startConnect(InternetAddress.loopbackIPv4, server.port);
        },
      );
      addTearDown(client.close);
      final headers = {
        'http://a.example': mediaHeadersGlitch({'Authorization': 'synthetic'}),
      };
      final response = await client.get(
        Uri.parse('http://a.example/start'),
        headers,
      );
      await response.stream.drain<void>();
      expect(received, {'/start': 'synthetic', '/next': null});
      expect(connected, ['8.8.8.8', '8.8.8.8']);
      await expectLater(
        client.get(Uri.parse('http://a.example/private'), headers),
        throwsFormatException,
      );
      expect(received.containsKey('/no'), isFalse);
      final compressed = await client.get(
        Uri.parse('http://b.example/gzip'),
        headers,
      );
      expect(compressed.contentLength, isNull);
      expect(
        await compressed.stream.fold<List<int>>([], (a, b) => a..addAll(b)),
        [111, 107],
      );
    },
  );

  test(
    'does not fall back to direct when a selected route cannot be validated',
    () async {
      var lookups = 0;
      final client = MediaRequestGlitch(
        lookup: (_) async {
          lookups++;
          return [InternetAddress('8.8.8.8')];
        },
      );
      addTearDown(client.close);
      final original = ExitRouteGlitch.lookup;
      ExitRouteGlitch.lookup = (_) => 45678;
      addTearDown(() => ExitRouteGlitch.lookup = original);
      await expectLater(
        client.get(Uri.parse('https://a.example/x'), {
          'https://a.example': {exitHeaderGlitch: 'node:test'},
        }),
        throwsFormatException,
      );
      expect(lookups, 0);
    },
  );
}
