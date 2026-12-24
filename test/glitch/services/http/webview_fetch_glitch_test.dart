import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/glitch/services/http/webview_fetch_glitch.dart';
import 'package:mangayomi/services/http/m_client.dart';

class _LocalClient extends HttpOverrides {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final evaluate = webviewEvaluateGlitch;
  final supported = webviewFetchSupportedGlitch;
  late List<Map<String, Object?>> asked;
  var finalUrl = 'https://example.org/last';

  setUp(() {
    asked = [];
    finalUrl = 'https://example.org/last';
    webviewFetchSupportedGlitch = () => true;
    webviewEvaluateGlitch = (url, arguments) async {
      asked.add(arguments);
      return WebviewAnswerGlitch(200, finalUrl, const {
        'content-type': 'image/png',
        'server': 'cloudflare',
      }, Uint8List.fromList([0, 255, 1]));
    };
  });
  tearDown(() {
    webviewEvaluateGlitch = evaluate;
    webviewFetchSupportedGlitch = supported;
  });

  Future<HttpClientResponse> post(Map<String, Object?> body, String key) async {
    final client = _LocalClient().createHttpClient(null);
    addTearDown(() => client.close(force: true));
    final request = await client.postUrl(
      Uri.parse('http://127.0.0.1:$cfPort$webviewFetchRouteGlitch'),
    );
    request.headers.set('x-glitch-key', key);
    request.write(jsonEncode(body));
    return request.close();
  }

  test('only this app reaches the bridge and gets the bytes back', () async {
    addTearDown(stopWebviewServerGlitch);
    await ensureWebviewServerGlitch();
    final body = {
      'url': 'https://example.org/a#part',
      'headers': {
        'Referer': 'https://example.org/',
        'Cookie': 'mine=1',
        'User-Agent': 'x',
        'X-A': '1',
      },
      'body': null,
      'follow': true,
    };
    final denied = await post(body, 'wrong');
    expect(denied.statusCode, 403);
    await denied.drain<void>();
    expect(asked, isEmpty);

    final response = await post(body, webviewFetchKeyGlitch);
    expect(response.statusCode, 200);
    expect(response.headers.value('x-glitch-url'), 'https://example.org/last');
    expect(response.headers.value('x-glitch-route'), '00');
    expect(response.headers.value('content-type'), 'image/png');
    expect(await response.expand((chunk) => chunk).toList(), [0, 255, 1]);
    expect(asked.single['url'], 'https://example.org/a');
    expect(asked.single['headers'], {'X-A': '1'});
    expect(asked.single['referrer'], 'https://example.org/');
  });

  test('other origins and odd addresses are refused', () async {
    for (final url in [
      'http://example.org/',
      'https://example.org:8443/',
      'https://me@example.org/',
      'https://192.168.0.1/',
      'https://[::1]/',
      'https://intranet/',
    ]) {
      expect(await webviewFetchGlitch(Uri.parse(url)), isNull, reason: url);
    }
    expect(asked, isEmpty);
    finalUrl = 'https://other.example.org/';
    expect(await webviewFetchGlitch(Uri.parse('https://example.org/')), isNull);
    webviewEvaluateGlitch = (_, _) => throw StateError('closed');
    expect(await webviewFetchGlitch(Uri.parse('https://example.org/')), isNull);
  });
}
