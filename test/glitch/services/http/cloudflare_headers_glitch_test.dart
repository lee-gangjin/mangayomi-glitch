import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:mangayomi/glitch/services/http/cloudflare_headers_glitch.dart';
import 'package:mangayomi/services/http/m_client.dart';
import 'package:mangayomi/utils/constant.dart';

http.Request request({String? userAgent, String? cookie}) {
  final request = http.Request('GET', Uri.parse('https://source.example/'));
  if (userAgent != null) request.headers['User-Agent'] = userAgent;
  if (cookie != null) request.headers['Cookie'] = cookie;
  return request;
}

const clearance = {HttpHeaders.cookieHeader: 'cf_clearance=abc; other=1'};

void main() {
  test('an image keeps the headers its extension names, in any case', () {
    // The app browser is only a fallback, and a page wins over its source.
    final source = imageHeadersGlitch(
      {'user-agent': 'App browser'},
      {'User-agent': 'Extension', 'Referer': 'https://source.example/'},
    );
    expect(source, {
      'User-agent': 'Extension',
      'Referer': 'https://source.example/',
    });
    expect(imageHeadersGlitch(source, {'referer': 'https://page.example/'}), {
      'User-agent': 'Extension',
      'referer': 'https://page.example/',
    });
    expect(imageHeadersGlitch({'user-agent': 'App browser'}, const {}), {
      'user-agent': 'App browser',
    });
  });

  test('a cookie expiry in seconds becomes milliseconds', () {
    expect(cookieExpiryMillisGlitch(1900000000), 1900000000000);
    expect(cookieExpiryMillisGlitch(1900000000000), 1900000000000);
    expect(cookieExpiryMillisGlitch(-1), -1);
    expect(cookieExpiryMillisGlitch(null), null);
  });

  test('only windows web views take the chosen user agent', () {
    expect(webviewUserAgentGlitch(windows: true, chosen: '"Chosen"'), 'Chosen');
    expect(webviewUserAgentGlitch(windows: false, chosen: 'Chosen'), null);
    expect(
      webviewUserAgentGlitch(windows: true, chosen: defaultUserAgent),
      null,
    );
  });

  test('a failed reread keeps the web view agent', () async {
    webviewAgentGlitch.current = 'Device WebView';
    webviewAgentGlitch.file = () async => throw StateError('no folder');
    await freshWebviewAgentGlitch('cf_clearance=x');
    expect(webviewAgentGlitch.current, 'Device WebView');
    webviewAgentGlitch.file = () async => File('/nonexistent/agent');
    await freshWebviewAgentGlitch('cf_clearance=x');
    expect(webviewAgentGlitch.current, 'Device WebView');
    webviewAgentGlitch.current = '';
  });

  group('stored Cloudflare headers', () {
    tearDown(() => webviewAgentGlitch.current = '');

    test('a clearance uses this device browser, not the chosen identity', () {
      webviewAgentGlitch.current = 'Device WebView';
      final passed = request(userAgent: 'Source browser');
      applyStoredRequestHeaders(
        passed,
        cookieHeaders: clearance,
        userAgent: 'Chosen or synced',
        useDefaultUserAgent: false,
      );
      expect(passed.headers['User-Agent'], 'Device WebView');
      final plain = request();
      applyStoredRequestHeaders(
        plain,
        cookieHeaders: const {HttpHeaders.cookieHeader: 'session=1'},
        userAgent: 'Chosen or synced',
        useDefaultUserAgent: false,
      );
      expect(plain.headers['User-Agent'], 'Chosen or synced');
      expect(
        pairedUserAgentGlitch('a=1; cf_clearance=x', 'Chosen'),
        'Device WebView',
      );
      expect(pairedUserAgentGlitch('a=1', 'Chosen'), 'Chosen');
      expect(clearanceUserAgentGlitch('Chosen'), 'Device WebView');
      webviewAgentGlitch.current = '';
      expect(clearanceUserAgentGlitch('Chosen'), 'Chosen');
      expect(pairedUserAgentGlitch('cf_clearance=x', 'Chosen'), 'Chosen');
    });

    test('clearance cookie replaces a source-specific user agent', () {
      final r = request(userAgent: 'Source browser');
      applyStoredRequestHeaders(
        r,
        cookieHeaders: clearance,
        userAgent: '"WebView browser"',
        useDefaultUserAgent: false,
      );
      expect(r.headers['User-Agent'], 'WebView browser');
      expect(r.headers['Cookie'], 'cf_clearance=abc; other=1');
    });

    test('cookies without clearance keep the source user agent', () {
      final r = request(userAgent: 'Source browser');
      applyStoredRequestHeaders(
        r,
        cookieHeaders: const {HttpHeaders.cookieHeader: 'session=1'},
        userAgent: 'WebView browser',
        useDefaultUserAgent: false,
      );
      expect(r.headers['User-Agent'], 'Source browser');
      expect(r.headers['Cookie'], 'session=1');
    });

    test('stored cookies merge into the source cookie header', () {
      final r = request(cookie: 'cf_clearance=old; other=2; mine=x');
      applyStoredRequestHeaders(
        r,
        cookieHeaders: clearance,
        userAgent: 'WebView browser',
        useDefaultUserAgent: false,
      );
      expect(r.headers['Cookie'], 'cf_clearance=abc; other=2; mine=x');
      expect(r.headers['User-Agent'], 'WebView browser');
    });

    test('empty stored user agent leaves the source user agent', () {
      final r = request(userAgent: 'Source browser');
      applyStoredRequestHeaders(
        r,
        cookieHeaders: clearance,
        userAgent: ' ',
        useDefaultUserAgent: false,
      );
      expect(r.headers['User-Agent'], 'Source browser');
    });

    test('nothing stored defers to the upstream path', () {
      final r = request(userAgent: 'Source browser');
      expect(
        applyStoredRequestHeadersGlitch(
          r,
          cookieHeaders: const {},
          userAgent: 'WebView browser',
        ),
        isFalse,
      );
      expect(r.headers, {'User-Agent': 'Source browser'});
    });

    test('cookie pairs ignore malformed parts', () {
      expect(cookiePairsGlitch(' a=1; ;b; c=x=y '), {'a': '1', 'c': 'x=y'});
      expect(cookiePairsGlitch(null), isEmpty);
    });

    test('quoted user agent values are unwrapped', () {
      expect(userAgentGlitch('"Mozilla/5.0 (X11)"'), 'Mozilla/5.0 (X11)');
      expect(userAgentGlitch('"   "'), isEmpty);
      expect(userAgentGlitch(null), isEmpty);
    });
  });
}
