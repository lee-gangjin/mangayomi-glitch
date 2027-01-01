import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:http/http.dart' as http;

class CastRelayGlitch {
  CastRelayGlitch(this.client);
  final http.Client client;
  HttpServer? _server;
  bool _closed = false;
  final _token = base64UrlEncode(
    List<int>.generate(24, (_) => Random.secure().nextInt(256)),
  );
  final _resources = <String, Future<void> Function(HttpRequest)>{};
  final _remote = <String, Uri>{};
  final _detectedTypes = <String, String>{};
  int _next = 0;
  Uri get base => Uri(
    scheme: 'http',
    host: _server!.address.address,
    port: _server!.port,
    path: '/$_token/',
  );

  Future<void> start({InternetAddress? address}) async {
    if (_closed) throw StateError('cast_cancelled');
    if (_server != null) return;
    address ??= await lanAddress();
    final server = await HttpServer.bind(address, 0, shared: false);
    if (_closed) {
      await server.close(force: true);
      throw StateError('cast_cancelled');
    }
    _server = server;
    server.listen((request) => unawaited(_serve(request)));
  }

  static Future<InternetAddress> lanAddress({InternetAddress? peer}) async {
    final interfaces = await NetworkInterface.list(
      type: peer?.type ?? InternetAddressType.IPv4,
      includeLoopback: peer?.isLoopback ?? false,
      includeLinkLocal: false,
    );
    if (peer != null) {
      final address = castSubnetAddressGlitch(peer, [
        for (final interface in interfaces)
          for (final address in interface.addresses)
            (address, address.prefixLength),
      ]);
      if (address != null) return address;
    }
    interfaces.sort((a, b) {
      int priority(String name) =>
          name == 'en0' || name.startsWith('wlan') || name.startsWith('wifi')
          ? 0
          : 1;
      return priority(a.name).compareTo(priority(b.name));
    });
    for (final interface in interfaces) {
      if (RegExp(r'^(utun|tun|tap|tailscale|docker|pdp|rmnet)')
          .hasMatch(interface.name)) {
        continue;
      }
      for (final address in interface.addresses) {
        if (address.type != InternetAddressType.IPv4) continue;
        final b = address.rawAddress;
        if (b[0] == 10 ||
            (b[0] == 172 && b[1] >= 16 && b[1] <= 31) ||
            (b[0] == 192 && b[1] == 168)) {
          return address;
        }
      }
    }
    throw const SocketException('cast_wifi_required');
  }

  Uri _add(Future<void> Function(HttpRequest) handler) {
    if (_resources.length >= 20000) throw StateError('cast_resource_limit');
    final id = '${_next++}';
    _resources[id] = handler;
    return base.resolve(id);
  }

  Uri json(Object value) => _add((request) async {
    final bytes = utf8.encode(jsonEncode(value));
    request.response.headers.contentType = ContentType.json;
    request.response.contentLength = bytes.length;
    if (request.method != 'HEAD') request.response.add(bytes);
  });

  Uri file(Future<File> Function() resolve, {String? contentType}) =>
      _add((request) async {
        final file = await resolve();
        final size = await file.length();
        final range = castByteRangeGlitch(request.headers.value('range'), size);
        if (range == null) {
          request.response.statusCode = HttpStatus.requestedRangeNotSatisfiable;
          request.response.headers.set('Content-Range', 'bytes */$size');
          return;
        }
        if (request.headers.value('range') != null) {
          request.response.statusCode = HttpStatus.partialContent;
          request.response.headers.set(
            'Content-Range',
            'bytes ${range.$1}-${range.$2 - 1}/$size',
          );
        }
        request.response.headers.set('Accept-Ranges', 'bytes');
        request.response.headers.set(
          'Content-Type',
          contentType ?? castMimeGlitch(file.path),
        );
        request.response.contentLength = range.$2 - range.$1;
        if (request.method != 'HEAD') {
          await request.response.addStream(file.openRead(range.$1, range.$2));
        }
      });

  Uri remote(Uri uri, Map<String, String> headers) {
    if (!['http', 'https'].contains(uri.scheme) || uri.host.isEmpty) {
      throw const FormatException('cast_invalid_url');
    }
    final key = jsonEncode([uri.toString(), headers]);
    return _remote.putIfAbsent(
      key,
      () => _add((request) => _forward(request, uri, headers, key)),
    );
  }

  Future<(http.StreamedResponse, Uri, Map<String, String>)> _fetch(
    String method,
    Uri uri,
    Map<String, String> headers,
  ) async {
    headers = Map.of(headers);
    for (var redirects = 0; redirects < 6; redirects++) {
      final request = http.Request(method, uri)..followRedirects = false;
      request.headers.addAll(headers);
      final response = await client
          .send(request)
          .timeout(const Duration(seconds: 20));
      final location = response.headers['location'];
      if (![301, 302, 303, 307, 308].contains(response.statusCode) ||
          location == null) {
        return (response, uri, headers);
      }
      await response.stream.listen(null).cancel();
      final next = uri.resolve(location);
      if (!['http', 'https'].contains(next.scheme)) {
        throw const FormatException('cast_invalid_url');
      }
      headers = _redirectHeaders(uri, next, headers);
      uri = next;
    }
    throw const HttpException('cast_redirect_limit');
  }

  Future<String> videoType(Uri uri, Map<String, String> headers) async {
    if (uri.path.toLowerCase().endsWith('.m3u8')) {
      return 'application/vnd.apple.mpegurl';
    }
    if (uri.path.toLowerCase().endsWith('.mpd')) return 'application/dash+xml';
    final (response, _, _) = await _fetch('GET', uri, {
      ...headers,
      'Range': 'bytes=0-2047',
    });
    final chunks = StreamIterator(
      response.stream.timeout(const Duration(seconds: 20)),
    );
    try {
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw HttpException('cast_http_${response.statusCode}');
      }
      final prefix = <int>[];
      while (prefix.length < 32 && await chunks.moveNext()) {
        prefix.addAll(chunks.current.take(32 - prefix.length));
      }
      if (utf8
          .decode(prefix, allowMalformed: true)
          .trimLeft()
          .startsWith('#EXTM3U')) {
        return 'application/vnd.apple.mpegurl';
      }
      final type = response.headers['content-type']?.split(';').first;
      return type != null &&
              (type.startsWith('video/') ||
                  type.contains('mpegurl') ||
                  type.contains('dash+xml'))
          ? type
          : castMimeGlitch(uri.path, video: true);
    } finally {
      await chunks.cancel();
    }
  }

  Future<void> _forward(
    HttpRequest request,
    Uri uri,
    Map<String, String> headers,
    String key,
  ) async {
    final forwarded = <String, String>{
      for (final entry in headers.entries)
        if (![
          'host',
          'connection',
          'content-length',
          'accept-encoding',
          'range',
        ].contains(entry.key.toLowerCase()))
          entry.key: entry.value,
      'Accept-Encoding': 'identity',
      if (request.headers.value('range') case final String range)
        'Range': range,
    };
    final (response, resolved, effectiveHeaders) = await _fetch(
      request.method,
      uri,
      forwarded,
    );
    final successful = response.statusCode >= 200 && response.statusCode < 300;
    final contentType =
        (successful ? _detectedTypes[key] : null) ??
        response.headers['content-type'] ??
        castMimeGlitch(resolved.path, video: true);
    final chunks = StreamIterator(
      response.stream.timeout(const Duration(seconds: 30)),
    );
    try {
      final first = <int>[];
      if (request.method != 'HEAD') {
        while (first.length < 568 && await chunks.moveNext()) {
          first.addAll(chunks.current);
        }
      }
      final hasData = first.isNotEmpty;
      final playlist =
          request.method != 'HEAD' &&
          response.statusCode == 200 &&
          (contentType.contains('mpegurl') ||
              utf8
                  .decode(first.take(32).toList(), allowMalformed: true)
                  .trimLeft()
                  .startsWith('#EXTM3U'));
      request.response.statusCode = response.statusCode;
      if (playlist) {
        final bytes = first;
        if (bytes.length > 2 * 1024 * 1024) {
          throw const FormatException('cast_playlist_limit');
        }
        while (await chunks.moveNext()) {
          if (bytes.length + chunks.current.length > 2 * 1024 * 1024) {
            throw const FormatException('cast_playlist_limit');
          }
          bytes.addAll(chunks.current);
        }
        final rewritten = castRewriteHlsGlitch(
          utf8.decode(bytes),
          resolved,
          (url) => remote(
            url,
            _redirectHeaders(resolved, url, effectiveHeaders)
              ..removeWhere((key, _) => key.toLowerCase() == 'range'),
          ),
        );
        final body = utf8.encode(rewritten);
        request.response.headers.set(
          'Content-Type',
          'application/vnd.apple.mpegurl',
        );
        request.response.contentLength = body.length;
        if (request.method != 'HEAD') request.response.add(body);
      } else {
        final transportStream =
            first.length >= 568 &&
            [0, 188, 376, 564].every(
              (offset) =>
                  first[offset] == 0x47 &&
                  first[offset + 1] & 0x80 == 0 &&
                  first[offset + 3] & 0x30 != 0,
            );
        if (successful && transportStream) _detectedTypes[key] = 'video/mp2t';
        request.response.headers.set(
          'Content-Type',
          transportStream ? 'video/mp2t' : contentType,
        );
        for (final name in [
          'content-length',
          'content-range',
          'accept-ranges',
        ]) {
          final value = response.headers[name];
          if (value != null) request.response.headers.set(name, value);
        }
        if (request.method != 'HEAD' && hasData) {
          request.response.add(first);
          while (await chunks.moveNext()) {
            request.response.add(chunks.current);
            await request.response.flush();
          }
        }
      }
    } finally {
      await chunks.cancel();
    }
  }

  Future<void> _serve(HttpRequest request) async {
    try {
      final path = request.uri.pathSegments;
      final handler = path.length == 2 && path.first == _token
          ? _resources[path.last]
          : null;
      if (handler == null) {
        request.response.statusCode = HttpStatus.notFound;
        return;
      }
      request.response.headers.set('Access-Control-Allow-Origin', '*');
      request.response.headers.set(
        'Access-Control-Allow-Methods',
        'GET, HEAD, OPTIONS',
      );
      request.response.headers.set(
        'Access-Control-Allow-Headers',
        'Range, Content-Type',
      );
      request.response.headers.set(
        'Access-Control-Expose-Headers',
        'Content-Length, Content-Range, Accept-Ranges',
      );
      request.response.headers.set(
        'Access-Control-Allow-Private-Network',
        'true',
      );
      request.response.headers.set('Cache-Control', 'no-store');
      if (request.method == 'OPTIONS') {
        request.response.statusCode = HttpStatus.noContent;
      } else if (request.method == 'GET' || request.method == 'HEAD') {
        await handler(request);
      } else {
        request.response.statusCode = HttpStatus.methodNotAllowed;
      }
    } catch (_) {
      try {
        request.response.statusCode = HttpStatus.badGateway;
      } catch (_) {}
    } finally {
      try {
        await request.response.close();
      } catch (_) {}
    }
  }

  Future<void> close() async {
    _closed = true;
    final server = _server;
    _server = null;
    _resources.clear();
    _remote.clear();
    _detectedTypes.clear();
    await server?.close(force: true);
  }
}

InternetAddress? castSubnetAddressGlitch(
  InternetAddress peer,
  Iterable<(InternetAddress, int)> addresses,
) {
  InternetAddress? selected;
  var longestPrefix = -1;
  final remote = peer.rawAddress;
  for (final (address, prefix) in addresses) {
    if (address.type != peer.type ||
        prefix <= longestPrefix ||
        prefix > remote.length * 8 ||
        address.isMulticast ||
        address.isLinkLocal ||
        address.rawAddress.every((byte) => byte == 0)) {
      continue;
    }
    final local = address.rawAddress;
    var matches = true;
    for (var bit = 0; bit < prefix; bit++) {
      if ((local[bit ~/ 8] ^ remote[bit ~/ 8]) & (1 << (7 - bit % 8)) != 0) {
        matches = false;
        break;
      }
    }
    if (matches) {
      selected = address;
      longestPrefix = prefix;
    }
  }
  return selected;
}

(int, int)? castByteRangeGlitch(String? range, int length) {
  if (range == null) return (0, length);
  final match = RegExp(r'^bytes=(\d*)-(\d*)$').firstMatch(range);
  if (match == null ||
      length == 0 ||
      (match[1]!.isEmpty && match[2]!.isEmpty)) {
    return null;
  }
  final first = int.tryParse(match[1]!);
  final last = int.tryParse(match[2]!);
  if ((match[1]!.isNotEmpty && first == null) ||
      (match[2]!.isNotEmpty && last == null)) {
    return null;
  }
  if (first == null) {
    return last == null || last <= 0 ? null : (max(0, length - last), length);
  }
  if (first >= length || (last != null && last < first)) return null;
  return (first, min(length - 1, last ?? length - 1) + 1);
}

String castRewriteHlsGlitch(String body, Uri source, Uri Function(Uri) relay) {
  String rewrite(String value) => value.startsWith('data:')
      ? value
      : relay(source.resolve(value)).toString();
  return body
      .split('\n')
      .map((line) {
        final trimmed = line.trim();
        if (trimmed.isEmpty) return line;
        if (!trimmed.startsWith('#')) return rewrite(trimmed);
        return line.replaceAllMapped(
          RegExp(r'URI="([^"]+)"'),
          (match) => 'URI="${rewrite(match[1]!)}"',
        );
      })
      .join('\n');
}

String castMimeGlitch(String path, {bool video = false}) {
  final extension = path.toLowerCase().split('.').last;
  return switch (extension) {
    'm3u8' => 'application/vnd.apple.mpegurl',
    'mpd' => 'application/dash+xml',
    'mp4' || 'm4v' => 'video/mp4',
    'webm' => 'video/webm',
    'mkv' => 'video/x-matroska',
    'ts' => 'video/mp2t',
    'jpg' || 'jpeg' => 'image/jpeg',
    'png' => 'image/png',
    'webp' => 'image/webp',
    'gif' => 'image/gif',
    'avif' => 'image/avif',
    'vtt' => 'text/vtt',
    _ => video ? 'video/mp4' : 'application/octet-stream',
  };
}

Map<String, String> _redirectHeaders(
  Uri source,
  Uri target,
  Map<String, String> headers,
) {
  final result = Map<String, String>.of(headers);
  if (source.origin != target.origin) {
    result.removeWhere(
      (key, _) => ['authorization', 'cookie'].contains(key.toLowerCase()),
    );
  }
  return result;
}
