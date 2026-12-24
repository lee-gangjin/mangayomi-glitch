import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/io_client.dart';
import 'package:mangayomi/glitch/services/http/certificate_policy_glitch.dart';
import 'package:mangayomi/services/http/m_client.dart';
import 'package:mangayomi/services/http/rhttp/src/model/settings.dart';
import 'package:mangayomi/glitch/services/http/sni_fragment_glitch.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = null;

  tearDown(() async {
    GlitchCertificatePolicy.configure(false);
    await GlitchSniProxy.stop();
    GlitchSniProxy.lastConfig = null;
  });

  test('old settings keep verification and the new option persists', () async {
    final directory = await Directory.systemTemp.createTemp('glitch-tls-');
    addTearDown(() => directory.delete(recursive: true));
    final store = SniFragmentConfigStore(() async => directory);
    expect((await store.load()).ignoreCertificateErrors, false);
    final old = SniFragmentConfig.fromJson({'enabled': true, 'fragments': 5});
    expect(old.ignoreCertificateErrors, false);
    final enabled = old.copyWith(ignoreCertificateErrors: true);
    await store.save(enabled);
    expect(await store.load(), enabled);
    await store.save(enabled.copyWith(ignoreCertificateErrors: false));
    expect(await store.load(), old);
  });

  test('Rust override preserves custom TLS, DNS, proxy and timeouts', () {
    const tls = TlsSettings(
      trustRootCertificates: false,
      trustedRootCertificates: ['custom root'],
      clientCertificate: ClientCertificate(
        certificate: 'cert',
        privateKey: 'key',
      ),
      minTlsVersion: TlsVersion.tls12,
      maxTlsVersion: TlsVersion.tls13,
    );
    const original = ClientSettings(
      tlsSettings: tls,
      proxySettings: ProxySettings.noProxy(),
      dnsSettings: DnsSettings.static(
        overrides: {
          'example.com': ['127.0.0.1'],
        },
      ),
      timeout: Duration(seconds: 7),
    );
    expect(glitchApplyCertificatePolicy(original, false), same(original));
    final ignored = glitchApplyCertificatePolicy(original, true);
    expect(ignored.tlsSettings!.verifyCertificates, false);
    expect(
      ignored.tlsSettings!.trustRootCertificates,
      tls.trustRootCertificates,
    );
    expect(
      ignored.tlsSettings!.trustedRootCertificates,
      same(tls.trustedRootCertificates),
    );
    expect(ignored.tlsSettings!.clientCertificate, same(tls.clientCertificate));
    expect(ignored.tlsSettings!.minTlsVersion, tls.minTlsVersion);
    expect(ignored.tlsSettings!.maxTlsVersion, tls.maxTlsVersion);
    expect(ignored.proxySettings, same(original.proxySettings));
    expect(ignored.dnsSettings, same(original.dnsSettings));
    expect(ignored.timeout, original.timeout);
    const upstream = ClientSettings(
      tlsSettings: TlsSettings(verifyCertificates: false),
    );
    expect(glitchApplyCertificatePolicy(upstream, false), same(upstream));
  });

  test(
    'cached Dart client rejects, accepts, then rejects the same certificate',
    () async {
      final server = await _httpsServer();
      addTearDown(() => server.close(force: true));
      final url = Uri.parse('https://localhost:${server.port}/');
      final client = MClient.httpClient(
        reqcopyWith: {'useDartHttpClient': true},
      );
      await expectLater(client.get(url), throwsA(isA<HandshakeException>()));
      await GlitchSniProxy.apply(
        const SniFragmentConfig(ignoreCertificateErrors: true),
        const SniProxyDns(),
      );
      expect(GlitchSniProxy.port, isNull);
      expect((await client.get(url)).body, 'ok');
      await GlitchSniProxy.apply(
        const SniFragmentConfig(),
        const SniProxyDns(),
      );
      await expectLater(client.get(url), throwsA(isA<HandshakeException>()));
    },
  );

  test(
    'an existing worker sees both toggles without being restarted',
    () async {
      final server = await _httpsServer();
      addTearDown(() => server.close(force: true));
      final replies = ReceivePort();
      final messages = StreamIterator(replies);
      final worker = await Isolate.spawn(_certificateWorker, [
        replies.sendPort,
        'https://localhost:${server.port}/',
      ]);
      addTearDown(() {
        worker.kill(priority: Isolate.immediate);
        replies.close();
      });
      expect(await messages.moveNext(), true);
      final commands = messages.current as SendPort;
      for (final enabled in [false, true, false]) {
        GlitchCertificatePolicy.configure(enabled);
        commands.send('get');
        expect(
          await messages.moveNext().timeout(const Duration(seconds: 5)),
          true,
        );
        expect(messages.current, enabled ? 'ok' : 'rejected');
      }
      commands.send('close');
    },
  );

  test('certificate toggles preserve a running SNI tunnel', () async {
    const config = SniFragmentConfig(enabled: true);
    await GlitchSniProxy.apply(config, const SniProxyDns());
    final port = GlitchSniProxy.port;
    expect(port, isNotNull);
    final socket = await Socket.connect(InternetAddress.loopbackIPv4, port!);
    addTearDown(socket.destroy);
    var disconnected = false;
    final subscription = socket.listen(
      (_) {},
      onDone: () => disconnected = true,
    );
    addTearDown(subscription.cancel);
    for (final enabled in [true, false]) {
      await GlitchSniProxy.apply(
        config.copyWith(ignoreCertificateErrors: enabled),
        const SniProxyDns(),
      );
      expect(GlitchCertificatePolicy.ignoreErrors, enabled);
      expect(GlitchSniProxy.port, port);
    }
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(disconnected, false);
  });
}

Future<HttpServer> _httpsServer() async {
  const pem = 'test/glitch/services/http/fixtures/tls_glitch.pem';
  final context = SecurityContext()
    ..useCertificateChain(pem)
    ..usePrivateKey(pem);
  final server = await HttpServer.bindSecure(
    InternetAddress.loopbackIPv4,
    0,
    context,
  );
  server.listen((request) {
    request.response.write('ok');
    request.response.close();
  }, onError: (Object _) {});
  return server;
}

Future<void> _certificateWorker(List<Object> args) async {
  final replies = args[0] as SendPort;
  final url = Uri.parse(args[1] as String);
  final commands = ReceivePort();
  final client = GlitchCertificateClient(
    (ignore, _) =>
        IOClient(glitchConfigureCertificateValidation(HttpClient(), ignore)),
  );
  replies.send(commands.sendPort);
  await for (final command in commands) {
    if (command == 'close') break;
    try {
      replies.send((await client.get(url)).body);
    } catch (_) {
      replies.send('rejected');
    }
  }
  client.close();
  commands.close();
}
