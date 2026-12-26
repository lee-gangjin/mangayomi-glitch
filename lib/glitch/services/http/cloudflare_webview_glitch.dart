part of '../../../services/http/m_client.dart';

final _cloudflareResolutionGlitch = CloudflareResolutionGlitch();

Future<void> _handleResolveCfGlitch(HttpRequest request) async {
  try {
    final data = jsonDecode(await utf8.decoder.bind(request).join());
    final url = data is Map && data['url'] is String
        ? Uri.tryParse(data['url'] as String)
        : null;
    if (url == null ||
        !['https', 'http'].contains(url.scheme) ||
        url.host.isEmpty ||
        url.userInfo.isNotEmpty) {
      request.response.statusCode = HttpStatus.badRequest;
      return;
    }
    final result = await _cloudflareResolutionGlitch.resolve(
      url,
      () => withWebviewExitGlitch(
        request.uri.queryParameters['exit'],
        () => _solveCloudflareWebviewGlitch(url),
      ),
    );
    request.response.headers.contentType = ContentType.json;
    request.response.write(jsonEncode({'result': result}));
  } catch (_) {
    request.response.statusCode = HttpStatus.badRequest;
  } finally {
    await request.response.close();
  }
}

String? webviewUserAgentGlitch({bool? windows, String? chosen}) {
  chosen = userAgentGlitch(
    chosen ?? settingsRepository.currentOrNull?.userAgent,
  );
  return (windows ?? Platform.isWindows) &&
          chosen.isNotEmpty &&
          chosen != defaultUserAgent
      ? chosen
      : null;
}

flutter_inappwebview.InAppWebViewSettings? webviewSettingsGlitch() {
  final agent = webviewUserAgentGlitch();
  return agent == null
      ? null
      : flutter_inappwebview.InAppWebViewSettings(userAgent: agent);
}

Future<bool> _solveCloudflareWebviewGlitch(Uri url) async {
  flutter_inappwebview.HeadlessInAppWebView? webview;
  flutter_inappwebview.InAppWebViewController? controller;
  var started = false;
  final webUri = flutter_inappwebview.WebUri(url.toString());
  Future<String?> clearance() async {
    final cookies = await flutter_inappwebview.CookieManager.instance(
      webViewEnvironment: webViewEnvironment,
    ).getCookies(url: webUri, webViewController: controller);
    for (final cookie in cookies) {
      if (cookie.name == 'cf_clearance') return cookie.value;
    }
    return null;
  }

  try {
    await E2eeCookiesGlitch.prepareWebview('$url');
    final previous = await clearance().timeout(const Duration(seconds: 2));
    webview = flutter_inappwebview.HeadlessInAppWebView(
      webViewEnvironment: webViewEnvironment,
      initialSettings: webviewSettingsGlitch(),
      initialUrlRequest: flutter_inappwebview.URLRequest(url: webUri),
      onWebViewCreated: (value) => controller = value,
    );
    await startCloudflareWebviewGlitch(
      start: webview.run,
      dispose: webview.dispose,
    );
    started = true;
    return await waitForClearanceGlitch(
      previous: previous,
      read: clearance,
      save: () async {
        final ua = await controller?.evaluateJavascript(
          source: 'navigator.userAgent',
        );
        if (ua is! String || ua.isEmpty) throw StateError('Missing browser UA');
        await MClient.setCookie(url.toString(), ua, controller);
      },
    );
  } catch (error, stack) {
    recordError(error, stack: stack, source: 'cloudflare_webview_glitch');
    return false;
  } finally {
    if (started) await webview?.dispose();
  }
}

Future<void> _saveWebviewCookiesGlitch(
  String url,
  String ua,
  flutter_inappwebview.InAppWebViewController? controller,
) async {
  final found =
      await flutter_inappwebview.CookieManager.instance(
        webViewEnvironment: webViewEnvironment,
      ).getCookies(
        url: flutter_inappwebview.WebUri(url),
        webViewController: controller,
      );
  final host = Uri.parse(url).host;
  if (found.isNotEmpty) {
    await noteCookieExpiryGlitch(host, {
      for (final cookie in found)
        cookie.name: (
          '${cookie.value}',
          cookieExpiryMillisGlitch(cookie.expiresDate),
        ),
    });
    await settingsRepository.update(
      (s) => s.cookiesList = mergeWebviewCookiesGlitch(
        s.cookiesList ?? const [],
        host,
        [
          for (final cookie in found)
            (cookie.name, '${cookie.value}', cookie.domain),
        ],
        E2eeCookiesGlitch.sameSite,
      ),
    );
  }
  await keepWebviewAgentGlitch(ua);
}
