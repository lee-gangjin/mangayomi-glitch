import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:http/http.dart' show BaseResponse, StreamedResponse;
import 'package:mangayomi/glitch/services/http/cloudflare_headers_glitch.dart';
import 'package:mangayomi/glitch/services/http/sni_fragment_glitch.dart';
import 'package:mangayomi/glitch/services/http/sni_webview_proxy_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/e2ee_cookies_glitch.dart';
import 'package:mangayomi/services/http/m_client.dart';

String webviewFetchKeyGlitch = () {
  final random = Random.secure();
  return base64Url.encode([for (var i = 0; i < 24; i++) random.nextInt(256)]);
}();

const webviewFetchRouteGlitch = '/webview_fetch';
const _limit = 16 << 20;

const _kept = {
  'cache-control',
  'cf-mitigated',
  'content-type',
  'date',
  'etag',
  'expires',
  'last-modified',
  'server',
};

const _script = r'''
const stop = new AbortController();
const timer = setTimeout(() => stop.abort(), 10000);
try {
  const r = await fetch(url, {
    method: body === null ? 'GET' : 'POST', headers, body, signal: stop.signal,
    referrer: referrer || 'about:client', redirect: follow ? 'follow' : 'error',
    mode: 'same-origin', credentials: 'include', cache: 'no-store',
  });
  const parts = [];
  let size = 0;
  const reader = r.body && r.body.getReader();
  while (reader) {
    const {done, value} = await reader.read();
    if (done) break;
    size += value.length;
    if (size > limit) { stop.abort(); return null; }
    parts.push(value);
  }
  const data = size === 0 ? '' : await new Promise((ok, bad) => {
    const file = new FileReader();
    file.onload = () => ok(file.result.slice(file.result.indexOf(',') + 1));
    file.onerror = () => bad(file.error);
    file.readAsDataURL(new Blob(parts));
  });
  return {status: r.status, url: r.url, headers: Object.fromEntries([...r.headers]), data};
} finally { clearTimeout(timer); }
''';

class WebviewAnswerGlitch {
  const WebviewAnswerGlitch(this.status, this.url, this.headers, this.body);
  final int status;
  final String url;
  final Map<String, String> headers;
  final Uint8List body;
}

class _Page {
  _Page(String origin) {
    final ready = Completer<InAppWebViewController>();
    view = HeadlessInAppWebView(
      webViewEnvironment: webViewEnvironment,
      initialData: InAppWebViewInitialData(
        data: '<!doctype html>',
        baseUrl: WebUri('$origin/'),
      ),
      onLoadStop: (controller, _) {
        if (!ready.isCompleted) ready.complete(controller);
      },
    );
    controller = () async {
      await E2eeCookiesGlitch.prepareWebview('$origin/');
      await view.run();
      return ready.future;
    }().timeout(const Duration(seconds: 7));
  }
  late final HeadlessInAppWebView view;
  late final Future<InAppWebViewController> controller;
  int active = 0;
  Timer? idle;
}

final _pages = <String, _Page>{};

bool webviewFetchableGlitch(Uri url) =>
    url.isScheme('https') &&
    !url.hasPort &&
    url.userInfo.isEmpty &&
    url.host.contains('.') &&
    InternetAddress.tryParse(url.host) == null;

Future<WebviewAnswerGlitch?> _evaluate(
  Uri url,
  Map<String, Object?> arguments,
) async {
  final page = _pages.putIfAbsent(url.origin, () => _Page(url.origin));
  page.idle?.cancel();
  page.active++;
  var broken = true;
  try {
    final controller = await page.controller;
    final reply = await controller
        .callAsyncJavaScript(functionBody: _script, arguments: arguments)
        .timeout(const Duration(seconds: 12));
    broken = reply == null;
    final value = reply?.value;
    if (value is! Map) return null;
    return WebviewAnswerGlitch(
      (value['status'] as num).toInt(),
      value['url'] as String,
      {
        for (final entry in (value['headers'] as Map).entries)
          if (_kept.contains(entry.key)) '${entry.key}': '${entry.value}',
      },
      base64Decode(value['data'] as String),
    );
  } finally {
    page.active--;
    void close() {
      if (identical(_pages[url.origin], page)) _pages.remove(url.origin);
      unawaited(page.view.dispose().catchError((Object _) {}));
    }

    if (broken && identical(_pages[url.origin], page)) {
      _pages.remove(url.origin);
    }
    if (page.active == 0) {
      page.idle?.cancel();
      broken ? close() : page.idle = Timer(const Duration(seconds: 20), close);
    }
  }
}

Future<WebviewAnswerGlitch?> Function(Uri url, Map<String, Object?> arguments)
webviewEvaluateGlitch = _evaluate;

bool Function() webviewFetchSupportedGlitch = () =>
    Platform.isAndroid || Platform.isIOS || Platform.isMacOS;

Future<WebviewAnswerGlitch?> webviewFetchGlitch(
  Uri url, {
  Map<String, String> headers = const {},
  String? body,
  bool follow = true,
}) async {
  if (!webviewFetchSupportedGlitch() ||
      webviewExitGlitch != null ||
      !webviewFetchableGlitch(url)) {
    return null;
  }
  try {
    final answer = await webviewEvaluateGlitch(url, {
      'url': '${url.removeFragment()}',
      'headers': {
        for (final entry in headers.entries)
          if (!const {
            'cookie',
            'user-agent',
            'referer',
            'accept-encoding',
            'connection',
          }.contains(entry.key.toLowerCase()))
            entry.key: entry.value,
      },
      'referrer': headers.entries
          .where((e) => e.key.toLowerCase() == 'referer')
          .firstOrNull
          ?.value,
      'body': body,
      'follow': follow,
      'limit': _limit,
    });
    if (answer == null || Uri.parse(answer.url).origin != url.origin) {
      return null;
    }
    return answer;
  } catch (_) {
    return null;
  }
}

Future<StreamedResponse?> webviewImageGlitch(
  BaseResponse response,
  Uri url,
  Map<String, String> headers,
) async {
  if (!isCloudflare(response) ||
      !cookiePairsGlitch(
        MClient.getCookiesPref('$url')[HttpHeaders.cookieHeader],
      ).containsKey('cf_clearance')) {
    return null;
  }
  final answer = await webviewFetchGlitch(url, headers: headers);
  if (answer == null || answer.status != HttpStatus.ok) return null;
  return StreamedResponse(
    Stream.value(answer.body),
    answer.status,
    contentLength: answer.body.length,
    headers: answer.headers,
  );
}

Future<void> handleWebviewFetchGlitch(HttpRequest request) async {
  final response = request.response;
  try {
    if (request.headers.value('x-glitch-key') != webviewFetchKeyGlitch) {
      response.statusCode = HttpStatus.forbidden;
      return;
    }
    final data = jsonDecode(await utf8.decoder.bind(request).join()) as Map;
    final url = Uri.parse(data['url'] as String);
    final answer = await webviewFetchGlitch(
      url,
      headers: (data['headers'] as Map).cast(),
      body: data['body'] as String?,
      follow: data['follow'] == true,
    );
    response.headers.set(
      'x-glitch-route',
      await GlitchSniProxy.route(url.host),
    );
    if (answer == null) {
      response.statusCode = HttpStatus.badGateway;
      return;
    }
    response.statusCode = answer.status;
    response.headers.removeAll(HttpHeaders.contentTypeHeader);
    answer.headers.forEach(response.headers.set);
    response.headers.set('x-glitch-url', answer.url);
    response.add(answer.body);
  } catch (_) {
    response.statusCode = HttpStatus.badRequest;
  } finally {
    await response.close();
  }
}
