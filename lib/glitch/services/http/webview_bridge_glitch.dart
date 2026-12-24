part of '../../../services/http/m_client.dart';

final _webviewBridgeGlitch = LoopbackServerGlitch((request) {
  if (request.method == 'POST' && request.uri.path == '/resolve_cf') {
    _handleResolveCf(request);
  } else if (request.method == 'POST' &&
      request.uri.path == '/evaluateJavascriptViaWebview') {
    _evaluateWithExitGlitch(request);
  } else if (request.method == 'POST' &&
      request.uri.path == webviewFetchRouteGlitch) {
    handleWebviewFetchGlitch(request);
  } else {
    request.response.statusCode = HttpStatus.notFound;
    unawaited(request.response.close());
  }
});

Future<void> startWebviewServerGlitch() async {
  try {
    await ensureWebviewServerGlitch();
  } catch (error) {
    debugPrint('[GlitchWebview] startup: ${error.runtimeType}');
    botToast(
      localizedMessage(
        (l10n) => l10n.cloudflare_resolution_webview_server_start_failed,
      ),
    );
  }
}

Future<void> ensureWebviewServerGlitch() async {
  cfPort = await _webviewBridgeGlitch.ensure();
}

Future<void> ensureWebviewServerForRequestGlitch() async {
  if (Platform.isIOS) await ensureWebviewServerGlitch();
}

Future<void> resumeWebviewServerGlitch() async {
  try {
    await ensureWebviewServerForRequestGlitch();
  } catch (error) {
    debugPrint('[GlitchWebview] resume: ${error.runtimeType}');
  }
}

Future<void> stopWebviewServerGlitch() async {
  await _webviewBridgeGlitch.close();
  cfPort = 0;
}

Uri webviewBridgeUriGlitch(String path, [http.BaseRequest? request]) {
  final exit = ExitRouteGlitch.ofRequest(request) ?? ExitRouteGlitch.current;
  return Uri.http('127.0.0.1:$cfPort', path, {'exit': ?exit});
}

Future<void> _evaluateWithExitGlitch(HttpRequest request) async {
  try {
    await withWebviewExitGlitch(
      request.uri.queryParameters['exit'],
      () => _evaluateJavascriptViaWebview(request),
    );
  } on ExitUnavailableGlitch catch (error) {
    request.response
      ..statusCode = HttpStatus.badGateway
      ..write(jsonEncode({'error': error.message}));
    await request.response.close();
  }
}
