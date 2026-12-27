import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/glitch/services/http/sni_webview_proxy_glitch.dart';
import 'package:mangayomi/glitch/services/wireguard/exit_route_glitch.dart';

void main() {
  group('webview proxy settings', () {
    test('android routes only https through the local CONNECT proxy', () {
      final settings = webviewProxySettingsGlitch(48799, android: true)!;
      final rule = settings.proxyRules.single;
      expect(rule.url, 'http://127.0.0.1:48799');
      expect(rule.schemeFilter, ProxySchemeFilter.MATCH_HTTPS);
      expect(settings.bypassRules, contains('127.0.0.1'));
      expect(rule.excludedDomains, contains('localhost'));
    });

    test('apple tunnels every scheme and keeps loopback excluded', () {
      final rule = webviewProxySettingsGlitch(
        1234,
        android: false,
      )!.proxyRules.single;
      expect(rule.schemeFilter, isNull);
      expect(rule.url, 'http://127.0.0.1:1234');
      expect(rule.excludedDomains, webviewProxyBypassGlitch);
    });

    test('no proxy port clears the override', () {
      expect(webviewProxySettingsGlitch(null, android: true), isNull);
    });
  });

  group('webview exit', () {
    late List<String?> applied;
    final lookup = ExitRouteGlitch.lookup;
    final supported = webviewProxySupportedGlitch;
    final override = webviewProxyOverrideGlitch;

    setUp(() {
      applied = [];
      ExitRouteGlitch.lookup = (exit) =>
          {'assistant': 7001, 'node:a': 7002}[exit];
      webviewProxySupportedGlitch = () => true;
      webviewProxyOverrideGlitch = (settings) async =>
          applied.add(settings?.proxyRules.single.url);
    });

    tearDown(() async {
      await applyWebviewProxyGlitch(null);
      ExitRouteGlitch.lookup = lookup;
      webviewProxySupportedGlitch = supported;
      webviewProxyOverrideGlitch = override;
    });

    test('an exit proxies every scheme on android too', () {
      final rule = webviewProxySettingsGlitch(
        7001,
        android: true,
        exit: true,
      )!.proxyRules.single;
      expect(rule.schemeFilter, isNull);
      expect(rule.excludedDomains, webviewProxyBypassGlitch);
    });

    test('the exit holds the override until its last WebView closes', () async {
      await applyWebviewProxyGlitch(48799);
      await acquireWebviewExitGlitch('assistant');
      await acquireWebviewExitGlitch('assistant');
      expect(webviewExitGlitch, 'assistant');
      await applyWebviewProxyGlitch(48800);
      await expectLater(
        acquireWebviewExitGlitch('node:a'),
        throwsA(
          isA<ExitUnavailableGlitch>().having(
            (e) => e.reason,
            'reason',
            contains('another WebView'),
          ),
        ),
      );
      await releaseWebviewExitGlitch();
      expect(webviewExitGlitch, 'assistant');
      await releaseWebviewExitGlitch();
      expect(webviewExitGlitch, isNull);
      expect(applied, [
        'http://127.0.0.1:48799',
        'http://127.0.0.1:7001',
        'http://127.0.0.1:7001',
        'http://127.0.0.1:48800',
      ]);
      expect(
        await withWebviewExitGlitch('node:a', () async => webviewExitGlitch),
        'node:a',
      );
      expect(applied.sublist(4), [
        'http://127.0.0.1:7002',
        'http://127.0.0.1:48800',
      ]);
    });

    test('a WebView is refused when its exit cannot be applied', () async {
      await expectLater(
        acquireWebviewExitGlitch('node:gone'),
        throwsA(isA<ExitUnavailableGlitch>()),
      );
      webviewProxyOverrideGlitch = (_) async => throw StateError('no proxy');
      await expectLater(
        acquireWebviewExitGlitch('assistant'),
        throwsA(isA<ExitUnavailableGlitch>()),
      );
      webviewProxySupportedGlitch = () => false;
      await expectLater(
        withWebviewExitGlitch('assistant', () async => fail('opened')),
        throwsA(isA<ExitUnavailableGlitch>()),
      );
      expect(webviewExitGlitch, isNull);
    });
  });

  group('webview switch', () {
    late List<int?> upstreams;
    final lookup = ExitRouteGlitch.lookup;
    final supported = webviewProxySupportedGlitch;
    final override = webviewProxyOverrideGlitch;
    final set = webviewSwitchSetGlitch;

    setUp(() {
      upstreams = [];
      ExitRouteGlitch.lookup = (exit) =>
          {'assistant': 7001, 'node:a': 7002}[exit];
      webviewProxyOverrideGlitch = (_) async => fail('ProxyController used');
      webviewSwitchSetGlitch = upstreams.add;
    });

    tearDown(() async {
      webviewSwitchPortGlitch = null;
      webviewProxySupportedGlitch = () => false;
      await applyWebviewProxyGlitch(null);
      ExitRouteGlitch.lookup = lookup;
      webviewProxySupportedGlitch = supported;
      webviewProxyOverrideGlitch = override;
      webviewSwitchSetGlitch = set;
    });

    test('the browser arguments point at the switch and skip loopback', () {
      expect(webviewSwitchArgumentsGlitch(null), isNull);
      expect(
        webviewSwitchArgumentsGlitch(47653),
        '--proxy-server=http://127.0.0.1:47653 '
        '--proxy-bypass-list=localhost;127.0.0.1;[::1]',
      );
    });

    test('the switch starts only on windows and may fail to start', () {
      expect(
        startWebviewSwitchGlitch(windows: false, start: () => fail('started')),
        isNull,
      );
      expect(webviewSwitchPortGlitch, isNull);
      expect(
        startWebviewSwitchGlitch(windows: true, start: () => null),
        isNull,
      );
      expect(
        startWebviewSwitchGlitch(
          windows: true,
          start: () => throw StateError('no library'),
        ),
        isNull,
      );
      expect(webviewSwitchPortGlitch, isNull);
      expect(
        startWebviewSwitchGlitch(windows: true, start: () => 9000),
        contains('--proxy-server=http://127.0.0.1:9000 '),
      );
      expect(webviewSwitchPortGlitch, 9000);
      expect(webviewProxySupportedGlitch(), isTrue);
    });

    test(
      'a lease points the switch at the exit and release restores',
      () async {
        startWebviewSwitchGlitch(windows: true, start: () => 9000);
        await applyWebviewProxyGlitch(48799);
        await acquireWebviewExitGlitch('assistant');
        await acquireWebviewExitGlitch('assistant');
        await expectLater(
          acquireWebviewExitGlitch('node:a'),
          throwsA(
            isA<ExitUnavailableGlitch>().having(
              (e) => e.reason,
              'reason',
              contains('another WebView'),
            ),
          ),
        );
        await releaseWebviewExitGlitch();
        await releaseWebviewExitGlitch();
        expect(upstreams, [48799, 7001, 7001, 48799]);
        await expectLater(
          acquireWebviewExitGlitch('node:gone'),
          throwsA(isA<ExitUnavailableGlitch>()),
        );
        expect(webviewExitGlitch, isNull);
        expect(upstreams.last, 48799);
      },
    );

    test('without the switch a windows WebView cannot use an exit', () async {
      startWebviewSwitchGlitch(windows: true, start: () => null);
      webviewProxySupportedGlitch = supported;
      await expectLater(
        acquireWebviewExitGlitch('assistant'),
        throwsA(
          isA<ExitUnavailableGlitch>().having(
            (e) => e.reason,
            'reason',
            'WebView cannot use an exit here',
          ),
        ),
      );
      expect(upstreams, isEmpty);
    });
  });
}
