import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:mangayomi/glitch/services/http/certificate_policy_glitch.dart';
import 'package:mangayomi/glitch/services/http/sni_fragment_glitch.dart';
import 'package:mangayomi/glitch/services/wireguard/exit_route_glitch.dart';
import 'package:mangayomi/glitch/services/wireguard/exit_store_glitch.dart';

Uri mediaUriGlitch(String value) {
  final uri = Uri.tryParse(value);
  if (value.length > 8192 ||
      uri == null ||
      !const ['http', 'https'].contains(uri.scheme) ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty ||
      uri.hasFragment ||
      uri.port < 1 ||
      uri.port > 65535 ||
      uri.host.toLowerCase() == 'localhost' ||
      uri.host.toLowerCase().endsWith('.localhost') ||
      uri.host.toLowerCase().endsWith('.local')) {
    throw const FormatException('Invalid media address');
  }
  final address = InternetAddress.tryParse(uri.host);
  if (address != null && !publicMediaAddressGlitch(address)) {
    throw const FormatException('Non-public media address');
  }
  return uri;
}

bool publicMediaAddressGlitch(InternetAddress address) {
  final b = address.rawAddress;
  if (b.length == 4) {
    return b[0] != 0 &&
        b[0] != 10 &&
        b[0] != 127 &&
        b[0] < 224 &&
        !(b[0] == 100 && b[1] >= 64 && b[1] <= 127) &&
        !(b[0] == 169 && b[1] == 254) &&
        !(b[0] == 172 && b[1] >= 16 && b[1] <= 31) &&
        !(b[0] == 192 &&
            (b[1] == 168 ||
                (b[1] == 0 && (b[2] == 0 || b[2] == 2)) ||
                (b[1] == 88 && b[2] == 99))) &&
        !(b[0] == 198 &&
            (b[1] == 18 || b[1] == 19 || (b[1] == 51 && b[2] == 100))) &&
        !(b[0] == 203 && b[1] == 0 && b[2] == 113);
  }
  return b.length == 16 &&
      b[0] >= 0x20 &&
      b[0] <= 0x3f &&
      !(b[0] == 0x20 && b[1] == 0x01 && b[2] < 2) &&
      !(b[0] == 0x20 && b[1] == 0x01 && b[2] == 0x0d && b[3] == 0xb8) &&
      !(b[0] == 0x3f && b[1] == 0xff && b[2] < 0x10) &&
      !(b[0] == 0x20 && b[1] == 0x02);
}

int? get mediaSourceGlitch => ExitRouteGlitch.ambientSource;

bool mediaSourceDirectGlitch(int? source) =>
    SourceExitGlitch.current[source] == null;

void mediaDirectGlitch([Map<String, String>? headers]) {
  if ((headers == null
          ? ExitRouteGlitch.current
          : ExitRouteGlitch.of(headers)) !=
      null) {
    throw const FormatException('Media route is not direct');
  }
}

Map<String, String> mediaHeadersGlitch(Map<String, String> headers) {
  const forbidden = {
    'host',
    'connection',
    'content-length',
    'transfer-encoding',
    'proxy-authorization',
    'proxy-connection',
    'upgrade',
    'te',
    'trailer',
    'accept-encoding',
    'range',
  };
  if (headers.length > 32) {
    throw const FormatException('Too many media headers');
  }
  var size = 0;
  final result = <String, String>{};
  for (final entry in headers.entries) {
    final name = entry.key.toLowerCase();
    size += name.length + entry.value.length;
    if (!RegExp(r'^[a-z0-9!#$%&\x27*+.^_`|~-]+$').hasMatch(name) ||
        forbidden.contains(name) ||
        result.containsKey(name) ||
        size > 16384 ||
        entry.value.codeUnits.any((c) => c < 32 || c == 127)) {
      throw const FormatException('Invalid media headers');
    }
    result[name] = entry.value;
  }
  return Map.unmodifiable(result);
}

class _MediaConnections {
  final clients = <(String, int?, bool), HttpClient>{};
  int users = 1;
}

class MediaRequestGlitch {
  MediaRequestGlitch({
    Future<List<InternetAddress>> Function(String)? lookup,
    Future<ConnectionTask<Socket>> Function(InternetAddress, int)? connect,
  }) : _lookup = lookup ?? InternetAddress.lookup,
       _connect = connect ?? Socket.startConnect;

  final Future<List<InternetAddress>> Function(String) _lookup;
  final Future<ConnectionTask<Socket>> Function(InternetAddress, int) _connect;
  var _pool = _MediaConnections();
  final _pending = <void Function()>{};
  bool _closed = false;

  void shareConnectionsWith(MediaRequestGlitch other) {
    if (_pool.users != 1 ||
        _pool.clients.isNotEmpty ||
        _pending.isNotEmpty ||
        identical(_pool, other._pool) ||
        _closed ||
        other._closed) {
      return;
    }
    _pool = other._pool;
    _pool.users++;
  }

  Future<HttpClient> _client(Uri uri) async {
    final sni = uri.scheme == 'https' ? GlitchSniProxy.port : null;
    final ignoreErrors = GlitchCertificatePolicy.ignoreErrors;
    final key = (uri.origin, sni, ignoreErrors);
    final clients = _pool.clients;
    if (clients[key] case final client?) return client;
    final peers = await _lookup(uri.host).timeout(const Duration(seconds: 15));
    if (_closed || peers.isEmpty || !peers.every(publicMediaAddressGlitch)) {
      throw const FormatException('Non-public media peer');
    }
    if (clients[key] case final client?) return client;
    if (clients.length >= 8) clients.remove(clients.keys.first)!.close();
    return clients[key] = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15)
      ..findProxy = ((_) => 'DIRECT')
      ..connectionFactory = (url, proxyHost, proxyPort) async {
        final task = await _connect(
          sni == null ? peers.first : InternetAddress.loopbackIPv4,
          sni ?? url.port,
        );
        return ConnectionTask.fromSocket(
          task.socket.then((socket) async {
            try {
              return await () async {
                if (sni != null) {
                  await openSniTunnelGlitch(socket, url, pin: peers.first);
                }
                return url.scheme != 'https'
                    ? socket
                    : await SecureSocket.secure(
                        socket,
                        host: url.host,
                        onBadCertificate: (_) =>
                            ignoreErrors &&
                            GlitchCertificatePolicy.ignoreErrors,
                      );
              }().timeout(const Duration(seconds: 15));
            } catch (_) {
              socket.destroy();
              rethrow;
            }
          }),
          task.cancel,
        );
      };
  }

  Future<http.StreamedResponse> get(
    Uri target,
    Map<String, Map<String, String>> headers, {
    String method = 'GET',
    String? range,
  }) async {
    if (_closed || _pending.length >= 8) {
      throw const FormatException('Media request failed');
    }
    var streaming = false;
    void Function()? abort;
    final expired = Completer<bool>();
    void cancel() {
      if (expired.isCompleted) return;
      expired.complete(false);
      abort?.call();
    }

    _pending.add(cancel);
    final timer = Timer(const Duration(seconds: 35), cancel);
    try {
      var uri = target;
      for (var hop = 0; hop < 4; hop++) {
        mediaUriGlitch(uri.toString());
        final scoped = headers[uri.origin] ?? const <String, String>{};
        mediaDirectGlitch(scoped);
        final client = await _client(uri);
        final HttpClientResponse response;
        try {
          final opened = await client.openUrl(method, uri);
          abort = opened.abort;
          if (expired.isCompleted) {
            opened.abort();
            throw const FormatException('Media request closed');
          }
          opened.followRedirects = false;
          (ExitRouteGlitch.strip(scoped) ?? const <String, String>{}).forEach(
            opened.headers.set,
          );
          opened.headers.set(HttpHeaders.acceptEncodingHeader, 'identity');
          if (range != null) {
            if (range.length > 128 ||
                !RegExp(r'^bytes=(?:\d+-\d*|-\d+)$').hasMatch(range)) {
              throw const FormatException('Invalid media range');
            }
            opened.headers.set(HttpHeaders.rangeHeader, range);
          }
          response = await opened.close();
        } catch (_) {
          _pool.clients.removeWhere((_, pooled) => identical(pooled, client));
          client.close();
          rethrow;
        }
        if (const [301, 302, 303, 307, 308].contains(response.statusCode)) {
          final location = response.headers.value(HttpHeaders.locationHeader);
          await response.listen((_) {}).cancel();
          if (location == null) {
            throw const FormatException('Invalid media redirect');
          }
          final next = mediaUriGlitch(uri.resolve(location).toString());
          if (uri.scheme == 'https' && next.scheme != 'https') {
            throw const FormatException('Media redirect downgrades TLS');
          }
          uri = next;
          continue;
        }
        final outputHeaders = <String, String>{};
        final decompressed =
            response.compressionState ==
            HttpClientResponseCompressionState.decompressed;
        response.headers.forEach((name, values) {
          if (!decompressed ||
              (name != 'content-encoding' && name != 'content-length')) {
            outputHeaders[name] = values.join(', ');
          }
        });
        Stream<List<int>> body() async* {
          final chunks = StreamIterator(response);
          try {
            while (await Future.any([chunks.moveNext(), expired.future])) {
              if (_closed) {
                throw const FormatException('Media request closed');
              }
              yield chunks.current;
            }
            if (expired.isCompleted) {
              throw const FormatException('Media request timed out');
            }
          } catch (_) {
            throw const FormatException('Media response failed');
          } finally {
            timer.cancel();
            _pending.remove(cancel);
            await chunks.cancel();
          }
        }

        streaming = true;
        return http.StreamedResponse(
          body(),
          response.statusCode,
          headers: outputHeaders,
          contentLength: decompressed || response.contentLength < 0
              ? null
              : response.contentLength,
          request: http.Request(method, uri),
        );
      }
      throw const FormatException('Too many media redirects');
    } catch (_) {
      throw const FormatException('Media request failed');
    } finally {
      if (!streaming) {
        timer.cancel();
        _pending.remove(cancel);
      }
    }
  }

  void close() {
    if (_closed) return;
    _closed = true;
    for (final cancel in _pending.toList()) {
      cancel();
    }
    if (--_pool.users > 0) return;
    for (final client in _pool.clients.values) {
      client.close(force: true);
    }
    _pool.clients.clear();
  }
}
