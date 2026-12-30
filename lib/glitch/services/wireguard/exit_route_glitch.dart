import 'dart:async';

import 'package:http/http.dart';
import 'package:mangayomi/glitch/services/wireguard/wireguard_tunnel_glitch.dart';

const exitHeaderGlitch = 'x-glitch-exit';
const exitAssistantGlitch = 'assistant';
const exitNodePrefixGlitch = 'node:';
const exitPortZoneGlitch = #glitchExitPort;
const _exitZone = #glitchExit;

String exitNodeGlitch(String name) => '$exitNodePrefixGlitch$name';

class ExitUnavailableGlitch extends ClientException {
  ExitUnavailableGlitch(this.exit, this.reason)
    : super('Exit "$exit" is unavailable: $reason');

  final String exit;
  final String reason;

  @override
  String toString() => message;
}

int? _nativeRoute(String exit) {
  try {
    return WireguardNativeGlitch.instance.route(exit);
  } catch (_) {
    return null;
  }
}

class ExitRouteGlitch {
  static String? ambient;
  static int? ambientSource;
  static int? Function(String exit) lookup = _nativeRoute;
  static Future<int> Function(String exit)? start;
  static final _taken = Expando<String>();

  static String? get current => Zone.current[_exitZone] as String? ?? ambient;

  static T run<T>(String? exit, T Function() body) =>
      exit == null ? body() : runZoned(body, zoneValues: {_exitZone: exit});

  static bool _marker(String name) => name.toLowerCase() == exitHeaderGlitch;

  static String? of(Map<String, String>? headers) {
    if (headers == null) return null;
    for (final entry in headers.entries) {
      if (!_marker(entry.key)) continue;
      final exit = Uri.decodeComponent(entry.value);
      if (exit.isEmpty) throw const FormatException('Empty exit marker');
      return exit;
    }
    return null;
  }

  static Map<String, String> stamp(Map<String, String>? headers, String? exit) {
    if (exit == null) return headers ?? {};
    return {
      for (final entry in (headers ?? const <String, String>{}).entries)
        if (!_marker(entry.key)) entry.key: entry.value,
      exitHeaderGlitch: Uri.encodeComponent(exit),
    };
  }

  static Map<String, String>? strip(Map<String, String>? headers) =>
      headers == null || !headers.keys.any(_marker)
      ? headers
      : {
          for (final entry in headers.entries)
            if (!_marker(entry.key)) entry.key: entry.value,
        };

  static String? take(BaseRequest request) {
    final marked = of(request.headers);
    if (marked == null) return _taken[request] ?? current;
    request.headers.removeWhere((name, _) => _marker(name));
    return _taken[request] = marked;
  }

  static String? ofRequest(BaseRequest? request) =>
      request == null ? null : of(request.headers) ?? _taken[request];

  static bool loopback(String host) =>
      host == 'localhost' ||
      host == '::1' ||
      host == '[::1]' ||
      RegExp(r'^127(\.\d{1,3}){3}$').hasMatch(host);

  static Future<int> port(String exit) async {
    final starter = start;
    if (starter != null) return starter(exit);
    final port = lookup(exit);
    if (port == null) {
      throw ExitUnavailableGlitch(exit, 'its tunnel is not running');
    }
    return port;
  }

  static Future<int?> portFor(String? exit, Uri uri) async =>
      exit == null || loopback(uri.host) ? null : port(exit);
}
