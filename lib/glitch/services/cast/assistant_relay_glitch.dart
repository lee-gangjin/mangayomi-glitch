import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:mangayomi/services/http/hls_proxy.dart';
import 'package:mangayomi/glitch/services/file_setting_glitch.dart';
import 'package:mangayomi/glitch/services/translate/assistant_client_glitch.dart';
import 'package:mangayomi/glitch/services/upscale/remote_upscale_glitch.dart';
import 'package:mangayomi/glitch/services/wireguard/exit_route_glitch.dart';

typedef CastAssistantSessionGlitch = ({String id, Uri url, String type});

Uri? castOriginGlitch(Uri? source) {
  if (source == null || !const {'http', 'https'}.contains(source.scheme)) {
    return null;
  }
  if (!const {'127.0.0.1', 'localhost', '::1'}.contains(source.host)) {
    return source;
  }
  final proxy = HlsProxyService.instance;
  if (proxy.isHlsAddressGlitch(source)) {
    return castOriginGlitch(proxy.castTargetGlitch(source));
  }
  final encoded = source.queryParameters['url'];
  if (encoded == null) return null;
  try {
    return castOriginGlitch(
      Uri.parse(utf8.decode(base64Url.decode(base64Url.normalize(encoded)))),
    );
  } on FormatException {
    return null;
  }
}

class CastAssistantGlitch {
  CastAssistantGlitch._();

  static final store = FileSettingGlitch<bool>(
    'glitch_cast_assistant',
    false,
    decodeBoolFileGlitch,
  );

  static bool get current => store.current;
  static Future<void> load() => store.load();

  static Future<dynamic> Function(
    String url,
    String token,
    String path,
    Map<String, Object?> body,
  )
  post = (url, token, path, body) => assistantPostGlitch(
    url,
    token,
    path,
    body,
    timeout: const Duration(seconds: 30),
  );
  static Future<dynamic> Function(RemoteUpscaleConfigGlitch config) health =
      _health;
  static (String, DateTime, bool)? _offered;

  static Future<CastAssistantSessionGlitch?> session(
    Uri? source,
    Map<String, String> headers,
    String title,
  ) async {
    await load();
    final origin = castOriginGlitch(source);
    if (!current) return _device('switch off');
    if (origin == null) return _device('source $source');
    if (origin.path.toLowerCase().endsWith('.mpd')) return _device('dash');
    final config = await RemoteUpscaleConfigStoreGlitch.read();
    if (config.url.trim().isEmpty) return _device('assistant url empty');
    if (!await offered(config)) return _device('health without cast_relay');
    try {
      final data = await post(config.url, config.token, 'v1/cast/session', {
        'url': origin.toString(),
        'headers': ExitRouteGlitch.strip(headers),
        'title': title,
      });
      if (data is! Map) return _device('response $data');
      final id = data['id'];
      final type = data['type'];
      final url = data['url'] is String ? Uri.tryParse(data['url']) : null;
      if (id is! String ||
          type is! String ||
          type.contains('dash+xml') ||
          url == null ||
          !const {'http', 'https'}.contains(url.scheme)) {
        return _device('response $data');
      }
      return (id: id, url: url, type: type);
    } catch (error) {
      return _device('register $error');
    }
  }

  static CastAssistantSessionGlitch? _device(String reason) {
    debugPrint('[GlitchCast] device relay: $reason');
    return null;
  }

  static Future<bool> offered(RemoteUpscaleConfigGlitch config) async {
    final key = '${config.url}\n${config.token}';
    final cached = _offered;
    if (cached != null &&
        cached.$1 == key &&
        DateTime.now().difference(cached.$2) <
            (cached.$3
                ? const Duration(minutes: 5)
                : const Duration(seconds: 30))) {
      return cached.$3;
    }
    var value = false;
    try {
      final data = await health(config);
      value = data is Map && data['cast_relay'] is Map;
    } catch (error) {
      debugPrint('[GlitchCast] health: $error');
    }
    _offered = (key, DateTime.now(), value);
    return value;
  }

  static void reset() => _offered = null;

  static Future<dynamic> _health(RemoteUpscaleConfigGlitch config) =>
      assistantHealthGlitch(config.url, config.token);
}
