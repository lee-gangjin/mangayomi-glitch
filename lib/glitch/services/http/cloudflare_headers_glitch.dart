import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart';
import 'package:mangayomi/glitch/services/file_setting_glitch.dart';
import 'package:mangayomi/glitch/services/http/request_pace_glitch.dart';

final webviewAgentGlitch = FileSettingGlitch<String>(
  'glitch_webview_agent',
  '',
  (text) => jsonDecode(text) as String,
);

Future<bool> keepWebviewAgentGlitch(String userAgent) async {
  final value = userAgentGlitch(userAgent);
  await webviewAgentGlitch.load();
  if (value.isNotEmpty && value != webviewAgentGlitch.current) {
    await webviewAgentGlitch.save(value);
  }
  return true;
}

Future<void> freshWebviewAgentGlitch(String? cookies) async {
  if (!(cookies ?? '').contains('cf_clearance=')) return;
  final kept = webviewAgentGlitch.current;
  try {
    await webviewAgentGlitch.reload();
  } catch (_) {}
  if (webviewAgentGlitch.current.isEmpty) webviewAgentGlitch.current = kept;
}

int? cookieExpiryMillisGlitch(int? reported) =>
    reported != null && reported > 0 && reported < 100000000000
    ? reported * 1000
    : reported;

String clearanceUserAgentGlitch(String? chosen) =>
    webviewAgentGlitch.current.isNotEmpty
    ? webviewAgentGlitch.current
    : userAgentGlitch(chosen);

String pairedUserAgentGlitch(String? cookies, String? chosen) =>
    (cookies ?? '').contains('cf_clearance=')
    ? clearanceUserAgentGlitch(chosen)
    : userAgentGlitch(chosen);

bool applyStoredRequestHeadersGlitch(
  BaseRequest request, {
  required Map<String, String> cookieHeaders,
  required String? userAgent,
}) {
  final stored = cookiePairsGlitch(cookieHeaders[HttpHeaders.cookieHeader]);
  if (stored.isEmpty) return false;
  final merged = {
    ...stored,
    ...cookiePairsGlitch(request.headers[HttpHeaders.cookieHeader]),
  };
  final clearance = stored['cf_clearance'];
  final normalized = pairedUserAgentGlitch(
    cookieHeaders[HttpHeaders.cookieHeader],
    userAgent,
  );
  if (clearance != null) merged['cf_clearance'] = clearance;
  if (normalized.isNotEmpty &&
      (clearance != null ||
          request.headers[HttpHeaders.userAgentHeader] == null)) {
    request.headers[HttpHeaders.userAgentHeader] = normalized;
  }
  request.headers[HttpHeaders.cookieHeader] = cookieHeaderGlitch(merged);
  return true;
}

Map<String, String> imageHeadersGlitch(
  Map<String, String>? source,
  Map<String, String>? page,
) {
  final named = {...?page?.keys.map((name) => name.toLowerCase())};
  return SourcePaceGlitch.carry(source, {
    for (final MapEntry(:key, :value) in (source ?? const {}).entries)
      if (!named.contains(key.toLowerCase())) key: value,
    ...?page,
  });
}

String userAgentGlitch(String? userAgent) {
  final value = (userAgent ?? '').trim();
  if (value.length >= 2 && value.startsWith('"') && value.endsWith('"')) {
    try {
      final decoded = jsonDecode(value);
      if (decoded is String) return decoded.trim();
    } catch (_) {}
  }
  return value;
}

Map<String, String> cookiePairsGlitch(String? header) {
  final pairs = <String, String>{};
  for (final part in (header ?? '').split(';')) {
    final index = part.indexOf('=');
    if (index <= 0) continue;
    final key = part.substring(0, index).trim();
    if (key.isNotEmpty) pairs[key] = part.substring(index + 1).trim();
  }
  return pairs;
}

String cookieHeaderGlitch(Map<String, String> pairs) =>
    pairs.entries.map((e) => '${e.key}=${e.value}').join('; ');
