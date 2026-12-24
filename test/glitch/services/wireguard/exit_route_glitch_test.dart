import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:mangayomi/glitch/services/http/certificate_policy_glitch.dart';
import 'package:mangayomi/glitch/services/http/hls_client_glitch.dart';
import 'package:mangayomi/glitch/services/http/sni_fragment_glitch.dart';
import 'package:mangayomi/glitch/services/wireguard/exit_route_glitch.dart';
import 'package:mangayomi/glitch/services/wireguard/exit_tunnels_glitch.dart';
import 'package:mangayomi/glitch/services/wireguard/wireguard_tunnel_glitch.dart';
import 'package:mangayomi/services/http/m_client.dart';
import 'package:mangayomi/services/http/rhttp/src/model/settings.dart';

class _Proxy {
  _Proxy(this.server, this.plain, this.secure) {
    server.listen(_serve);
  }

  final ServerSocket server;
  final int plain;
  final int secure;
  final lines = <String>[];
  final heads = <String>[];

  static Future<_Proxy> start(int plain, int secure) async => _Proxy(
    await ServerSocket.bind(InternetAddress.loopbackIPv4, 0),
    plain,
    secure,
  );

  int get port => server.port;

  Future<void> _serve(Socket client) async {
    final buffered = <int>[];
    Socket? origin;
    client.listen(
      (chunk) async {
        if (origin != null) return origin!.add(chunk);
        buffered.addAll(chunk);
        final end = latin1.decode(buffered).indexOf('\r\n\r\n');
        if (end < 0) return;
        final head = latin1.decode(buffered.sublist(0, end + 4));
        lines.add(head.split('\r\n').first);
        heads.add(head.toLowerCase());
        final connect = head.startsWith('CONNECT ');
        // ignore: close_sinks
        final target = await Socket.connect(
          InternetAddress.loopbackIPv4,
          connect ? secure : plain,
        );
        origin = target;
        target.listen(
          client.add,
          onDone: client.destroy,
          onError: (Object _) => client.destroy(),
        );
        if (connect) {
          client.add(
            ascii.encode('HTTP/1.1 200 Connection established\r\n\r\n'),
          );
          target.add(buffered.sublist(end + 4));
        } else {
          target.add(buffered);
        }
      },
      onDone: () => origin?.destroy(),
      onError: (Object _) => origin?.destroy(),
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = null;

  late HttpServer plain;
  late HttpServer secure;
  late _Proxy first;
  late _Proxy second;
  late List<Map<String, String>> seen;
  late Map<String, String> configs;
  late ExitTunnelsGlitch manager;
  late bool handshake;
  late List<int> stopped;

  void answer(HttpRequest request) {
    final headers = <String, String>{};
    request.headers.forEach((name, values) => headers[name] = values.join(','));
    seen.add(headers);
    request.response
      ..write('ok')
      ..close();
  }

  setUp(() async {
    seen = [];
    stopped = [];
    handshake = true;
    plain = await HttpServer.bind(InternetAddress.loopbackIPv4, 0)
      ..listen(answer);
    const pem = 'test/glitch/services/http/fixtures/tls_glitch.pem';
    secure =
        await HttpServer.bindSecure(
            InternetAddress.loopbackIPv4,
            0,
            SecurityContext()
              ..useCertificateChain(pem)
              ..usePrivateKey(pem),
          )
          ..listen(answer, onError: (Object _) {});
    first = await _Proxy.start(plain.port, secure.port);
    second = await _Proxy.start(plain.port, secure.port);
    configs = {
      exitAssistantGlitch: '${first.port}',
      exitNodeGlitch('집'): '${second.port}',
      exitNodeGlitch('broken'): '',
    };
    manager = ExitTunnelsGlitch(
      tunnels: WireguardTunnelsGlitch(
        startNative: (config) async {
          if (config.isEmpty) {
            throw const WireguardExceptionGlitch('missing PrivateKey');
          }
          final port = int.parse(config);
          return (handle: port, port: port);
        },
        stopNative: (handle) {
          stopped.add(handle);
          return true;
        },
        statusNative: (_) => WireguardStatusGlitch(
          handshakeAge: handshake ? Duration.zero : null,
          error: handshake ? null : 'peer does not answer',
        ),
      ),
      config: (exit) async =>
          configs[exit] ??
          (throw ExitUnavailableGlitch(
            exit,
            'this exit node is not registered on this device',
          )),
      stamp: (_) => '',
      setRoute: (_, _) {},
      handshakeTimeout: const Duration(milliseconds: 200),
    );
    ExitRouteGlitch.start = manager.portFor;
    GlitchCertificatePolicy.configure(true);
  });

  tearDown(() async {
    ExitRouteGlitch.start = null;
    ExitRouteGlitch.ambient = null;
    GlitchCertificatePolicy.configure(false);
    await GlitchSniProxy.stop();
    GlitchSniProxy.lastConfig = null;
    await plain.close(force: true);
    await secure.close(force: true);
    await first.server.close();
    await second.server.close();
  });

  Map<String, String> marked(String exit) =>
      ExitRouteGlitch.stamp({'X-Test': '1'}, exit);

  test('the marker round-trips and never survives stripping', () {
    final headers = marked(exitNodeGlitch('집'));
    expect(headers[exitHeaderGlitch], isNot(contains('집')));
    expect(ExitRouteGlitch.of(headers), 'node:집');
    expect(ExitRouteGlitch.of({'X-Glitch-Exit': 'assistant'}), 'assistant');
    expect(ExitRouteGlitch.strip(headers), {'X-Test': '1'});
    expect(ExitRouteGlitch.stamp(headers, null), same(headers));
    expect(ExitRouteGlitch.of(const {'A': 'b'}), isNull);
    expect(
      () => ExitRouteGlitch.of({exitHeaderGlitch: ''}),
      throwsFormatException,
    );
    final request = http.Request('GET', Uri.parse('http://a.test/'))
      ..headers.addAll(headers);
    expect(ExitRouteGlitch.take(request), 'node:집');
    expect(request.headers, {'X-Test': '1'});
    expect(ExitRouteGlitch.take(request), 'node:집');
    expect(ExitRouteGlitch.ofRequest(request), 'node:집');
  });

  test('http and https requests of a marked source leave through its proxy '
      'without the marker', () async {
    final client = MClient.httpClient(reqcopyWith: {'noProxy': true});
    final http = await client.get(
      Uri.parse('http://origin.test:8080/page?x=1'),
      headers: marked(exitAssistantGlitch),
    );
    expect(http.body, 'ok');
    expect(first.lines, ['GET http://origin.test:8080/page?x=1 HTTP/1.1']);
    final https = await client.get(
      Uri.parse('https://origin.test/secure'),
      headers: marked(exitAssistantGlitch),
    );
    expect(https.body, 'ok');
    expect(first.lines.last, 'CONNECT origin.test:443 HTTP/1.1');
    expect(second.lines, isEmpty);
    expect(seen, hasLength(2));
    for (final headers in seen) {
      expect(headers['x-test'], '1');
      expect(headers.keys, isNot(contains(exitHeaderGlitch)));
    }
    expect(first.heads.join(), isNot(contains(exitHeaderGlitch)));
  });

  test('two sources use two exits and a third stays direct', () async {
    final client = MClient.init(showCloudFlareError: false);
    await client.get(
      Uri.parse('http://one.test/'),
      headers: marked(exitAssistantGlitch),
    );
    await client.get(
      Uri.parse('http://two.test/'),
      headers: marked(exitNodeGlitch('집')),
    );
    await hlsClientGlitch.get(
      Uri.parse('http://three.test/'),
      headers: marked(exitNodeGlitch('집')),
    );
    final direct = await client.get(
      Uri.parse('http://127.0.0.1:${plain.port}/direct'),
    );
    expect(direct.body, 'ok');
    expect(first.lines, ['GET http://one.test/ HTTP/1.1']);
    expect(second.lines, [
      'GET http://two.test/ HTTP/1.1',
      'GET http://three.test/ HTTP/1.1',
    ]);
    expect(seen, hasLength(4));
    expect(manager.running, {exitAssistantGlitch, 'node:집'});
  });

  test('a request without marker or ambient exit never asks for a tunnel, '
      'and loopback stays direct under an ambient exit', () async {
    final created = <(bool, int?)>[];
    final client = GlitchCertificateClient((ignore, port) {
      created.add((ignore, port));
      return http.Client();
    });
    addTearDown(client.close);
    final local = Uri.parse('http://127.0.0.1:${plain.port}/');
    await client.get(local);
    expect(created, [(true, null)]);
    expect(manager.running, isEmpty);
    await ExitRouteGlitch.run(exitAssistantGlitch, () => client.get(local));
    ExitRouteGlitch.ambient = exitAssistantGlitch;
    await client.get(local, headers: marked(exitAssistantGlitch));
    expect(created, [(true, null)]);
    expect(manager.running, isEmpty);
    expect(first.lines, isEmpty);
    expect(seen, hasLength(3));
    expect(seen.last.keys, isNot(contains(exitHeaderGlitch)));
  });

  test('clients are never shared between exits', () async {
    final created = <int?>[];
    final client = GlitchCertificateClient((ignore, port) {
      created.add(port);
      return http.Client();
    });
    addTearDown(client.close);
    Future<void> get(String? exit) => client
        .get(
          Uri.parse('http://127.0.0.1:${plain.port}/'),
          headers: exit == null ? null : marked(exit),
        )
        .then((_) {});
    ExitRouteGlitch.start = null;
    final ports = {exitAssistantGlitch: 1, 'node:집': 2};
    final lookup = ExitRouteGlitch.lookup;
    addTearDown(() => ExitRouteGlitch.lookup = lookup);
    ExitRouteGlitch.lookup = (exit) => ports[exit];
    final route = ExitRouteGlitch.portFor;
    expect(await route('assistant', Uri.parse('http://a.test/')), 1);
    expect(await route('node:집', Uri.parse('https://a.test/')), 2);
    expect(await route(null, Uri.parse('https://a.test/')), isNull);
    expect(await route('assistant', Uri.parse('http://localhost/')), isNull);
    await get(null);
    await get(exitAssistantGlitch);
    expect(created, [null]);
    final routed = GlitchCertificateClient((ignore, port) {
      created.add(port);
      return _Echo();
    });
    for (final exit in [exitAssistantGlitch, 'node:집', null, 'node:집']) {
      final response = await routed.get(
        Uri.parse('http://a.test/'),
        headers: exit == null ? null : marked(exit),
      );
      expect(response.body, isNot(contains(exitHeaderGlitch)));
    }
    ExitRouteGlitch.ambient = exitAssistantGlitch;
    await routed.get(Uri.parse('http://a.test/'));
    expect(created, [null, 1, 2, null]);
    ports['assistant'] = 3;
    await routed.get(Uri.parse('http://a.test/'));
    expect(created.last, 3);
  });

  test('an exit replaces the SNI proxy, DNS overrides and noProxy', () async {
    await GlitchSniProxy.apply(
      const SniFragmentConfig(enabled: true, ignoreCertificateErrors: true),
      const SniProxyDns(),
    );
    final sni = GlitchSniProxy.port!;
    final site = Uri.parse('https://site.test/');
    expect(glitchFindProxy(site), 'PROXY 127.0.0.1:$sni');
    expect(exitFindProxyGlitch(null)(site), 'PROXY 127.0.0.1:$sni');
    expect(exitFindProxyGlitch(7)(site), 'PROXY 127.0.0.1:7');
    expect(
      exitFindProxyGlitch(7)(Uri.parse('http://site.test/')),
      'PROXY 127.0.0.1:7',
    );
    expect(exitFindProxyGlitch(7)(Uri.parse('http://127.0.0.1:9/')), 'DIRECT');
    final settings = ClientSettings(
      proxySettings: const ProxySettings.noProxy(),
      dnsSettings: DnsSettings.dynamic(resolver: (_) async => ['1.2.3.4']),
    );
    expect(glitchApplySniProxy(settings).proxySettings, isA<NoProxy>());
    final routed = runZoned(
      () => glitchApplySniProxy(settings),
      zoneValues: {exitPortZoneGlitch: 7},
    );
    final proxy =
        (routed.proxySettings as CustomProxyList).proxies.single as StaticProxy;
    expect(proxy.url, 'http://127.0.0.1:7');
    expect(proxy.condition, ProxyCondition.all);
    expect(routed.dnsSettings, isNull);
    final client = MClient.httpClient(reqcopyWith: {'useDartHttpClient': true});
    await client.get(
      Uri.parse('https://site.test/'),
      headers: marked(exitAssistantGlitch),
    );
    expect(first.lines, ['CONNECT site.test:443 HTTP/1.1']);
  });

  test(
    'a missing node or a tunnel that cannot start fails the request',
    () async {
      final client = MClient.httpClient();
      Future<void> fails(String exit, String reason) => expectLater(
        client.get(Uri.parse('http://origin.test/'), headers: marked(exit)),
        throwsA(
          isA<ExitUnavailableGlitch>()
              .having((e) => e.exit, 'exit', exit)
              .having((e) => '$e', 'message', contains(reason)),
        ),
      );
      await fails('node:gone', 'not registered on this device');

      await fails('node:broken', 'missing PrivateKey');
      handshake = false;
      await fails(exitAssistantGlitch, 'peer does not answer');

      expect(stopped, [first.port, first.port]);
      expect(manager.running, isEmpty);
      ExitRouteGlitch.start = null;
      await fails('node:집', 'its tunnel is not running');
      expect(seen, isEmpty);
      expect(first.lines + second.lines, isEmpty);
    },
  );
}

class _Echo extends http.BaseClient {
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async =>
      http.StreamedResponse(
        Stream.value(utf8.encode(jsonEncode(request.headers))),
        200,
      );
}
