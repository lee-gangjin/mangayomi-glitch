import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart';
import 'package:mangayomi/services/http/m_client.dart';
import 'package:mangayomi/glitch/services/http/media_request_glitch.dart';
import 'package:mangayomi/utils/extension_request.dart';
import 'package:mangayomi/glitch/services/wireguard/exit_route_glitch.dart';

Future<String> readSubtitleGlitch(
  String address,
  Map<String, String> headers,
  GlitchRequestCancellation cancellation, {
  MediaRequestGlitch? client,
}) async {
  Future<String> read(int status, Stream<List<int>> body) async {
    if (status != 200) throw FormatException('HTTP $status');
    final bytes = <int>[];
    await for (final chunk in body) {
      if (bytes.length + chunk.length > 4 * 1024 * 1024) {
        throw const FormatException('too large');
      }
      bytes.addAll(chunk);
    }
    try {
      return utf8.decode(bytes);
    } on FormatException {
      throw const FormatException('not UTF-8');
    }
  }

  final uri = mediaUriGlitch(address);
  final scoped = mediaHeadersGlitch(headers);
  cancellation.throwIfCancelled();
  if (ExitRouteGlitch.of(scoped) != null) {
    return openSubtitleAddressGlitch(uri, scoped, cancellation, read);
  }
  final request = client ?? MediaRequestGlitch();
  final detach = cancellation.listen(request.close);
  try {
    final response = await request.get(uri, {uri.origin: scoped});
    return await read(response.statusCode, response.stream);
  } finally {
    detach();
    request.close();
  }
}

Future<T> openSubtitleAddressGlitch<T>(
  Uri uri,
  Map<String, String> headers,
  GlitchRequestCancellation cancellation,
  Future<T> Function(int status, Stream<List<int>> body) read,
) async {
  final client = defaultClientGlitch();
  final detach = cancellation.listen(client.close);
  final timer = Timer(const Duration(seconds: 30), client.close);
  try {
    final response = await client.send(
      Request('GET', uri)
        ..followRedirects = false
        ..headers.addAll(headers),
    );
    final result = await read(response.statusCode, response.stream);
    cancellation.throwIfCancelled();
    return result;
  } finally {
    timer.cancel();
    detach();
    client.close();
  }
}
