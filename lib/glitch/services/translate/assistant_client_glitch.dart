import 'package:flutter/foundation.dart';

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:mangayomi/glitch/services/isolate_service_glitch.dart';
import 'package:mangayomi/glitch/services/upscale/remote_upscale_glitch.dart';

HttpClient assistantClientGlitch = _newClient();

HttpClient _newClient() => HttpClient()
  ..connectionTimeout = const Duration(seconds: 15)
  ..idleTimeout = const Duration(seconds: 120);

void assistantClientResetGlitch() {
  assistantClientGlitch.close(force: true);
  assistantClientGlitch = _newClient();
}

dynamic _decode(Uint8List bytes) => jsonDecode(utf8.decode(bytes));

Future<Map<String, dynamic>> assistantHealthGlitch(
  String url,
  String token, {
  Duration timeout = const Duration(seconds: 15),
  HttpClient? shared,
}) async {
  final client =
      shared ?? (HttpClient()..connectionTimeout = const Duration(seconds: 10));
  try {
    return await (() async {
      final request = await client.getUrl(
        remoteUpscaleEndpointGlitch(url, 'v1/health'),
      );
      request.followRedirects = false;
      if (token.isNotEmpty) {
        request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
      }
      final response = await request.close();
      if (response.statusCode != HttpStatus.ok) {
        throw HttpException('HTTP ${response.statusCode}');
      }
      final bytes = BytesBuilder(copy: false);
      await for (final chunk in response) {
        if (bytes.length + chunk.length > 65536) {
          throw const HttpException('Glitch Assistant response too large');
        }
        bytes.add(chunk);
      }
      return jsonDecode(utf8.decode(bytes.takeBytes())) as Map<String, dynamic>;
    })().timeout(timeout);
  } finally {
    if (shared == null) client.close(force: true);
  }
}

Future<(int, Uint8List)> assistantRequestGlitch(
  String method,
  Uri url,
  String token, {
  Map<String, Object?>? body,
  int maxBytes = 8 << 20,
  HttpClient? shared,
}) async {
  final request = await (shared ?? assistantClientGlitch).openUrl(method, url);
  if (token.isNotEmpty) {
    request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
  }
  if (body != null) {
    request.headers.contentType = ContentType.json;
    request.write(jsonEncode(body));
  }
  final response = await request.close().timeout(const Duration(seconds: 30));
  final builder = BytesBuilder(copy: false);
  await response
      .forEach((chunk) {
        if (builder.length + chunk.length > maxBytes) {
          throw const HttpException('Glitch Assistant response too large');
        }
        builder.add(chunk);
      })
      .timeout(const Duration(seconds: 60));
  return (response.statusCode, builder.takeBytes());
}

Future<dynamic> assistantPostGlitch(
  String url,
  String token,
  String path,
  Map<String, Object?> body, {
  Uint8List? bodyBytes,
  String method = 'POST',
  Duration timeout = const Duration(minutes: 3),
  int maxBytes = 1024 * 1024,
  GlitchRequestCancellation? cancellation,
}) async {
  cancellation?.throwIfCancelled();
  HttpClientRequest? pending;
  StreamSubscription<List<int>>? reading;
  final done = Completer<void>();
  void abort(Object error) {
    pending?.abort(error);
    reading?.cancel();
    if (reading != null && !done.isCompleted) done.completeError(error);
  }

  final deadline = Timer(timeout, () => abort(const HttpException('timeout')));
  final detach = cancellation?.listen(
    () => abort(const GlitchRequestCancelled()),
  );
  try {
    final request = await assistantClientGlitch.openUrl(
      method,
      remoteUpscaleEndpointGlitch(url, path),
    );
    pending = request;
    cancellation?.throwIfCancelled();
    request.headers.contentType = ContentType.json;
    if (token.isNotEmpty) {
      request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
    }
    if (method != 'GET') {
      request.add(bodyBytes ?? utf8.encode(jsonEncode(body)));
    }
    final response = await request.close();
    final bytes = BytesBuilder(copy: false);
    reading = response.listen(
      (chunk) {
        if (bytes.length + chunk.length > maxBytes) {
          abort(const HttpException('bad_response'));
          return;
        }
        bytes.add(chunk);
      },
      onError: done.completeError,
      onDone: done.complete,
      cancelOnError: true,
    );
    await done.future;
    if (response.statusCode == 404) {
      throw HttpException(
        method == 'GET' ? 'not_found' : 'assistant_update_required',
      );
    }
    final data = bytes.takeBytes();
    final dynamic decoded = data.length > 64 * 1024
        ? await compute(_decode, data)
        : _decode(data);
    if (response.statusCode != HttpStatus.ok) {
      final code = decoded is Map && decoded['error'] is Map
          ? decoded['error']['code']
          : null;
      throw HttpException(
        code is String ? code : 'HTTP ${response.statusCode}',
      );
    }
    cancellation?.throwIfCancelled();
    return decoded;
  } catch (_) {
    cancellation?.throwIfCancelled();
    rethrow;
  } finally {
    detach?.call();
    deadline.cancel();
  }
}
