import 'dart:convert';
import 'dart:io';

import 'package:mangayomi/glitch/services/translate/assistant_client_glitch.dart';
import 'package:mangayomi/glitch/services/upscale/remote_upscale_glitch.dart';

Future<Map<String, dynamic>> assistantAdminGlitch(
  RemoteUpscaleConfigGlitch config,
  String path, [
  Map<String, Object?>? body,
]) async {
  final dynamic reply = await assistantPostGlitch(
    config.url,
    config.token,
    'v1/admin/request',
    {'path': path, 'body': ?body},
    timeout: Duration(seconds: path == '/api/state' ? 5 : 130),
    maxBytes: 2 * 1024 * 1024,
  );
  if (reply is! Map || reply['status'] is! int || reply['body'] is! String) {
    throw const HttpException('bad_response');
  }
  if (reply['status'] == 404) {
    throw const HttpException('assistant_update_required');
  }
  final dynamic data = jsonDecode(reply['body'] as String);
  if (data is! Map<String, dynamic>) throw const HttpException('bad_response');
  if (reply['status'] != 200 && reply['status'] != 202) {
    throw HttpException(
      data['error'] is String ? data['error'] as String : 'bad_response',
    );
  }
  return data;
}
