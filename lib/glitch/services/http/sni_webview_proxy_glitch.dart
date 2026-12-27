import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:mangayomi/glitch/services/wireguard/exit_route_glitch.dart';
import 'package:mangayomi/glitch/services/wireguard/wireguard_tunnel_glitch.dart';

const webviewProxyBypassGlitch = ['localhost', '127.0.0.1', '[::1]'];

ProxySettings? webviewProxySettingsGlitch(
  int? port, {
  required bool android,
  bool exit = false,
}) {
  if (port == null) return null;
  return ProxySettings(
    proxyRules: [
      ProxyRule(
        url: 'http://127.0.0.1:$port',
        schemeFilter: android && !exit ? ProxySchemeFilter.MATCH_HTTPS : null,
        excludedDomains: webviewProxyBypassGlitch,
      ),
    ],
    bypassRules: webviewProxyBypassGlitch,
  );
}

int? webviewSwitchPortGlitch;

void Function(int? upstream) webviewSwitchSetGlitch = (upstream) =>
    WireguardNativeGlitch.instance.setSwitch(upstream);

String? webviewSwitchArgumentsGlitch(int? port) => port == null
    ? null
    : '--proxy-server=http://127.0.0.1:$port '
          '--proxy-bypass-list=${webviewProxyBypassGlitch.join(';')}';

String? startWebviewSwitchGlitch({bool? windows, int? Function()? start}) {
  if (!(windows ?? Platform.isWindows)) return null;
  try {
    webviewSwitchPortGlitch =
        (start ?? WireguardNativeGlitch.instance.startSwitch)();
  } catch (error) {
    debugPrint('[GlitchSniProxy] webview switch: ${error.runtimeType}');
  }
  return webviewSwitchArgumentsGlitch(webviewSwitchPortGlitch);
}

bool Function() webviewProxySupportedGlitch = () =>
    webviewSwitchPortGlitch != null ||
    (Platform.isAndroid || Platform.isIOS || Platform.isMacOS) &&
        InAppWebViewPlatform.instance != null;

Future<void> _target(int? port, {bool exit = false}) async {
  if (webviewSwitchPortGlitch != null) {
    return webviewSwitchSetGlitch(port);
  }
  await webviewProxyOverrideGlitch(
    webviewProxySettingsGlitch(port, android: Platform.isAndroid, exit: exit),
  );
}

Future<void> Function(ProxySettings? settings) webviewProxyOverrideGlitch =
    (settings) async {
      final controller = ProxyController.instance();
      if (settings == null) {
        await controller.clearProxyOverride();
      } else {
        await controller.setProxyOverride(settings: settings);
      }
    };

int? _basePort;
String? _exit;
var _holders = 0;

String? get webviewExitGlitch => _exit;

Future<void> applyWebviewProxyGlitch(int? port) async {
  _basePort = port;
  if (_holders > 0 || !webviewProxySupportedGlitch()) return;
  try {
    await _target(port);
  } catch (error) {
    debugPrint('[GlitchSniProxy] webview proxy: ${error.runtimeType}');
  }
}

Future<void> acquireWebviewExitGlitch(String exit) async {
  if (_holders > 0 && _exit != exit) {
    throw ExitUnavailableGlitch(
      exit,
      'another WebView is open through "$_exit"',
    );
  }
  if (!webviewProxySupportedGlitch()) {
    throw ExitUnavailableGlitch(exit, 'WebView cannot use an exit here');
  }
  _holders++;
  _exit = exit;
  try {
    await _target(await ExitRouteGlitch.port(exit), exit: true);
  } catch (error) {
    await releaseWebviewExitGlitch();
    if (error is ExitUnavailableGlitch) rethrow;
    throw ExitUnavailableGlitch(exit, 'WebView proxy was not set ($error)');
  }
}

Future<void> releaseWebviewExitGlitch() async {
  if (_holders == 0 || --_holders > 0) return;
  _exit = null;
  await applyWebviewProxyGlitch(_basePort);
}

Future<T> withWebviewExitGlitch<T>(
  String? exit,
  Future<T> Function() body,
) async {
  if (exit == null) return body();
  await acquireWebviewExitGlitch(exit);
  try {
    return await body();
  } finally {
    await releaseWebviewExitGlitch();
  }
}
