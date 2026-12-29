import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/widgets.dart';
import 'package:mangayomi/eval/model/m_bridge.dart';
import 'package:mangayomi/glitch/utils/locale_glitch.dart';
import 'package:mangayomi/services/external_browser.dart';
import 'package:mangayomi/utils/error_toast.dart';

bool _isolated = false;

Future<bool> linuxWebviewBlockedGlitch(BuildContext context, String url) async {
  if (!Platform.isLinux || _isolated) return false;
  final bin = File(Platform.resolvedExecutable).parent.path;
  _isolated = await linuxWebviewIsolatedGlitch(
    '$bin/../libexec/webkit-probe-glitch',
  );
  if (_isolated || !context.mounted) return false;
  final opened =
      const {'http', 'https'}.contains(Uri.tryParse(url)?.scheme) &&
      await ExternalBrowser.open(url);
  botToast(
    opened
        ? appKoGlitch
              ? '내부 웹뷰를 사용할 수 없어 외부 브라우저에서 열었습니다. 외부 브라우저의 로그인·인증 쿠키는 앱에 적용되지 않습니다.'
              : 'In-app WebView is unavailable, so the page was opened in your browser. Sign-in and verification cookies from the browser do not apply to the app.'
        : appKoGlitch
        ? '내부 웹뷰와 외부 브라우저를 모두 열 수 없습니다.'
        : 'Neither the in-app WebView nor an external browser could be opened.',
  );
  return true;
}

Future<bool> linuxWebviewIsolatedGlitch(
  String probe, {
  Duration timeout = const Duration(seconds: 20),
}) async {
  Process? process;
  try {
    process = await Process.start(probe, const []);
    unawaited(process.stdout.drain<void>());
    final output = StringBuffer();
    final errors = process.stderr
        .transform(const Utf8Decoder(allowMalformed: true))
        .listen(output.write)
        .asFuture<void>();
    final code = await process.exitCode.timeout(timeout);
    if (code == 0) return true;
    await errors.timeout(const Duration(seconds: 1), onTimeout: () {});
    final lines = output.toString().trim().split('\n');
    recordError(
      linuxWebviewBlockReasonGlitch(code),
      source: 'linux_webview_sandbox_glitch',
      detail: lines.skip(max(0, lines.length - 5)).join('\n'),
    );
    return false;
  } catch (error, stack) {
    process?.kill(ProcessSignal.sigkill);
    recordError(error, stack: stack, source: 'linux_webview_sandbox_glitch');
    return false;
  }
}

String linuxWebviewBlockReasonGlitch(int code) =>
    'WebView opened externally: ${switch (code) {
      2 => 'WebKit sandbox is not isolated',
      124 => 'WebKit probe timed out',
      127 => 'WebKit library is missing',
      < 0 => 'WebKit probe crashed',
      _ => 'WebKit probe failed',
    }} (exit $code)';
