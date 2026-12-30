import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:mangayomi/services/http/m_client.dart';
import 'package:mangayomi/services/http/doh/doh_providers.dart';
import 'package:mangayomi/services/http/rhttp/src/model/settings.dart';

void main() {
  ClientSettings build({int timeout = 25, bool verify = false}) =>
      ClientSettings(
        throwOnStatusCode: false,
        timeout: Duration(seconds: timeout),
        timeoutSettings: const TimeoutSettings(
          connectTimeout: Duration(seconds: 10),
        ),
        tlsSettings: TlsSettings(verifyCertificates: verify),
        proxySettings: const CustomProxyList([
          StaticProxy.https('http://127.0.0.1:48799'),
        ]),
      );

  test('equal settings built twice share one pool key', () {
    expect(rhttpPoolKeyGlitch(build()), rhttpPoolKeyGlitch(build()));
    expect(
      rhttpPoolKeyGlitch(build(timeout: 30)),
      isNot(rhttpPoolKeyGlitch(build())),
    );
    expect(
      rhttpPoolKeyGlitch(build(verify: true)),
      isNot(rhttpPoolKeyGlitch(build())),
    );
    expect(
      rhttpPoolKeyGlitch(build().copyWith(proxySettings: null)),
      isNot(rhttpPoolKeyGlitch(build())),
    );
  });

  test('memoized resolvers keep dynamic DNS settings poolable', () {
    final provider = DoHProviders.byId.values.first;
    final a = ClientSettings(
      dnsSettings: DnsSettings.dynamic(resolver: dohResolverGlitch(provider)),
    );
    final b = ClientSettings(
      dnsSettings: DnsSettings.dynamic(resolver: dohResolverGlitch(provider)),
    );
    expect(rhttpPoolKeyGlitch(a), rhttpPoolKeyGlitch(b));
    final custom = ClientSettings(
      dnsSettings: DnsSettings.dynamic(
        resolver: dohResolverGlitch(DoHProviders.custom('https://x/dns')),
      ),
    );
    expect(rhttpPoolKeyGlitch(custom), isNot(rhttpPoolKeyGlitch(a)));
    expect(
      rhttpPoolKeyGlitch(
        ClientSettings(
          dnsSettings: DnsSettings.dynamic(
            resolver: staticDnsResolverGlitch('1.1.1.1'),
          ),
        ),
      ),
      rhttpPoolKeyGlitch(
        ClientSettings(
          dnsSettings: DnsSettings.dynamic(
            resolver: staticDnsResolverGlitch('1.1.1.1'),
          ),
        ),
      ),
    );
    final fresh = ClientSettings(
      dnsSettings: DnsSettings.dynamic(resolver: (_) async => []),
    );
    expect(rhttpPoolKeyGlitch(fresh), isNot(rhttpPoolKeyGlitch(a)));
  });

  test('a shared pooled client ignores close from one caller', () async {
    final inner = _Recorder();
    final shared = SharedClientGlitch(inner);
    shared.close();
    expect(inner.closed, isFalse);
    await shared.send(http.Request('GET', Uri.parse('http://x/')));
    expect(inner.sent, 1);
  });
}

class _Recorder extends http.BaseClient {
  var closed = false;
  var sent = 0;
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    sent++;
    return http.StreamedResponse(const Stream.empty(), 200);
  }

  @override
  void close() => closed = true;
}
