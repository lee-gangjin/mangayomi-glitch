import 'package:mangayomi/glitch/services/http/loopback_server_glitch.dart'; // GLITCH
import 'package:mangayomi/glitch/services/http/sni_fragment_glitch.dart'; // GLITCH
import 'package:mangayomi/glitch/services/http/certificate_policy_glitch.dart'; // GLITCH
import 'package:http/io_client.dart'; // GLITCH
import 'package:mangayomi/glitch/services/http/hls_owner_glitch.dart'; // GLITCH
import 'package:mangayomi/glitch/services/http/media_request_glitch.dart'; // GLITCH
import 'package:mangayomi/glitch/services/http/hls_key_glitch.dart'; // GLITCH
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
part '../../glitch/services/http/hls_input_glitch.dart'; // GLITCH

enum HlsProxyResourceType { playlist, fmp4, transportStream, subtitle, key }

typedef HlsProxyUrlBuilder = String Function(
  Uri upstream,
  HlsProxyResourceType type,
);

/// Rewrites every URI in an HLS playlist so the player only talks to the
/// loopback proxy. This also gives disguised fMP4 segments a media extension,
/// which lets players identify them from their contents instead of rejecting
/// an upstream `.html` suffix before probing the bytes.
String rewriteHlsPlaylist(
  String body,
  Uri playlistUri,
  HlsProxyUrlBuilder buildProxyUrl,
) {
  final isMaster =
      body.contains('#EXT-X-STREAM-INF') || body.contains('#EXT-X-MEDIA:');
  final usesFmp4 = body.contains('#EXT-X-MAP:');
  final uriAttribute = RegExp(r'URI="([^"]+)"');
  final lines = const LineSplitter().convert(body);
  final rewritten = <String>[];

  for (final line in lines) {
    if (line.startsWith('#')) {
      rewritten.add(
        line.replaceAllMapped(uriAttribute, (match) {
          final reference = match.group(1)!;
          final type = switch (line) {
            String value when value.startsWith('#EXT-X-MAP:') =>
              HlsProxyResourceType.fmp4,
            String value
                when value.startsWith('#EXT-X-KEY:') ||
                    value.startsWith('#EXT-X-SESSION-KEY:') =>
              HlsProxyResourceType.key,
            String value
                when value.startsWith('#EXT-X-MEDIA:') ||
                    value.startsWith('#EXT-X-I-FRAME-STREAM-INF:') ||
                    value.startsWith('#EXT-X-RENDITION-REPORT:') =>
              HlsProxyResourceType.playlist,
            String value
                when value.startsWith('#EXT-X-PART:') ||
                    value.startsWith('#EXT-X-PRELOAD-HINT:') =>
              _mediaResourceType(reference, usesFmp4),
            _ => HlsProxyResourceType.playlist,
          };
          return 'URI="${_rewriteReference(reference, type, playlistUri, buildProxyUrl)}"';
        }),
      );
      continue;
    }

    if (line.trim().isEmpty) {
      rewritten.add(line);
      continue;
    }

    final type = isMaster
        ? HlsProxyResourceType.playlist
        : _mediaResourceType(line, usesFmp4);
    rewritten.add(
      _rewriteReference(line.trim(), type, playlistUri, buildProxyUrl),
    );
  }

  return '${rewritten.join('\n')}\n';
}

HlsProxyResourceType _mediaResourceType(String reference, bool usesFmp4) {
  if (usesFmp4) return HlsProxyResourceType.fmp4;

  final path = Uri.tryParse(reference)?.path.toLowerCase() ?? '';
  if (path.endsWith('.m3u8')) return HlsProxyResourceType.playlist;
  if (path.endsWith('.vtt')) return HlsProxyResourceType.subtitle;
  if (path.endsWith('.mp4') || path.endsWith('.m4s') || path.endsWith('.m4a')) {
    return HlsProxyResourceType.fmp4;
  }
  return HlsProxyResourceType.transportStream;
}

String _rewriteReference(
  String reference,
  HlsProxyResourceType type,
  Uri playlistUri,
  HlsProxyUrlBuilder buildProxyUrl,
) {
  try {
    return buildProxyUrl(playlistUri.resolve(reference), type);
  } on FormatException {
    return reference;
  }
}

class HlsProxyService {
  HlsProxyService._();

  static final HlsProxyService instance = HlsProxyService._();

  static const _maxSessions = 32;
  static const _sessionLifetime = Duration(hours: 4);
  static const _maxPlaylistBytes = 4 * 1024 * 1024;

  // GLITCH
  final _client = hlsClientGlitch;
  late final _prefetch = HlsPrefetchGlitch.disk(_client);
  final _sessions = <String, _HlsProxySession>{};
  late final _listenerGlitch = LoopbackServerGlitch(_handleRequest) // GLITCH
    ..rebound.listen((_) {
      for (final session in _sessions.values) {
        session.routesGlitch.access = _HlsRoutesGlitch.token();
      }
    });

  // GLITCH
  static final _audioType = RegExp(r'[:,]TYPE=AUDIO(?:,|$)');
  static final _audioUri = RegExp(r'[:,]URI="([^"]+)"');

  void _primeAudio(HlsInputGlitch input) {
    if (input._audio != null) return;
    final audio = input._audio = {};
    final master = input.bodies[input.entry]!;
    if (!master.contains('#EXT-X-MEDIA:')) return;
    final seen = <Uri>{};
    for (final line in LineSplitter.split(master)) {
      if (!line.startsWith('#EXT-X-MEDIA:') ||
          !_audioType.hasMatch(line)) {
        continue;
      }
      final reference = _audioUri.firstMatch(line)?[1];
      if (reference == null) continue;
      final playlist = input.entry.resolve(reference);
      final body = input.bodies[playlist];
      if (body == null ||
          !seen.add(playlist) ||
          !body.contains('#EXT-X-ENDLIST') ||
          body.contains('#EXT-X-BYTERANGE')) {
        continue;
      }
      for (final name
          in LineSplitter.split(body).map((s) => s.trim())) {
        if (name.isEmpty || name.startsWith('#')) continue;
        final segment = playlist.resolve(name);
        final type = input.allowed[segment];
        if (type == HlsProxyResourceType.transportStream ||
            type == HlsProxyResourceType.fmp4) {
          audio.putIfAbsent(segment, () => _readAudio(input, segment));
        }
        break;
      }
      if (audio.length == 2) break;
    }
  }

  Future<(String?, List<int>)?> _readAudio(HlsInputGlitch input, Uri uri) async {
    try {
      final response = await input.client.get(uri, input.headersByOrigin);
      const limit = 512 * 1024;
      final bytes = await HlsProxyService._readLimited(response.stream, limit);
      return response.statusCode == 200 && bytes.isNotEmpty
          ? (response.headers['content-type'], bytes)
          : null;
    } catch (_) {
      return null;
    }
  }

  void _trimInputsGlitch(String keeping) {
    const limit = 32 * 1024 * 1024;
    var bytes = _sessions.values.fold<int>(
      0, (sum, session) => sum + (session.inputGlitch?.retainedBytes ?? 0),
    );
    if (bytes <= limit) return;
    final expired = <String>[];
    for (final entry in _sessions.entries) {
      final input = entry.value.inputGlitch;
      if (input == null || entry.key == keeping) continue;
      expired.add(entry.key);
      bytes -= input.retainedBytes;
      if (bytes <= limit) break;
    }
    for (final token in expired) {
      _sessions.remove(token)?.inputGlitch?.close();
      _prefetch.forget(token);
    }
  }

  Future<String> createUrl(
    String upstreamUrl,
    Map<String, String> headers, {
    Duration start = Duration.zero, // GLITCH
  }) async {
    if (ownedHlsUrlGlitch(upstreamUrl, headers) case final owned?) return owned; // GLITCH
    final upstream = _validatedUpstream(Uri.parse(upstreamUrl)); // GLITCH
    final keyGlitch = HlsKeyGlitch(headers); // GLITCH
    final port = await _ensureServer(); // GLITCH
    _removeExpiredSessions();

    while (_sessions.length >= _maxSessions) {
      _sessions.values.first.inputGlitch?.close(); // GLITCH
      _prefetch.forget(_sessions.entries.first.key); // GLITCH
      _sessions.remove(_sessions.entries.first.key);
    }

    final token = _HlsRoutesGlitch.token();
    _sessions[token] = _HlsProxySession(
      Map.unmodifiable(keyGlitch.headers),
      keyGlitch,
      start,
    );
    _warmGlitch(token, upstream); // GLITCH
    return _buildUrl(port, token, upstream, HlsProxyResourceType.playlist); // GLITCH
  }

  Future<int> _ensureServer() => _listenerGlitch.ensure(); // GLITCH

  bool _isPlaylistGlitch(Uri uri) =>
      uri.pathSegments.lastOrNull == 'playlist.m3u8' &&
      _sessionTokenGlitch(uri) != null;

  void claimPlaybackGlitch(
    Iterable<String?> urls,
    Object owner, {
    bool inputsOnly = false,
  }) {
    HlsInputGlitch? first;
    for (final uri in urls.nonNulls.map(Uri.tryParse).nonNulls) {
      if (uri.pathSegments.lastOrNull != 'playlist.m3u8') continue;
      final session = _sessions[_sessionTokenGlitch(uri)];
      if (session == null) continue;
      if (session.inputGlitch case final input?) {
        input.owners.add(owner);
        first ??= input;
        if (first.source == input.source) {
          input.client.shareConnectionsWith(first.client);
        }
      } else if (!inputsOnly) {
        session
          ..ownerGlitch = owner
          ..stoppedGlitch = false;
      }
    }
  }

  void stopPrefetchGlitch(Object owner) {
    _sessions.removeWhere((token, session) {
      if (session.inputGlitch case final input?) {
        if (!input.owners.remove(owner) || input.owners.isNotEmpty) {
          return false;
        }
        input.close();
        return true;
      }
      if (identical(session.ownerGlitch, owner)) {
        session
          ..ownerGlitch = null
          ..stoppedGlitch = true;
        _prefetch.forget(token);
      }
      return false;
    });
  }

  void setPlaybackStartGlitch(Uri uri, Duration start) {
    if (uri.pathSegments.lastOrNull != 'playlist.m3u8') return;
    final token = _sessionTokenGlitch(uri);
    final session = _sessions[token];
    if (token == null || session == null || session.isExpired) return;
    if (session.startGlitch != start) _prefetch.forget(token);
    session.startGlitch = start;
    final upstream = session.routesGlitch.targets[uri.queryParameters['url']]!;
    _reopenGlitch(token, session, upstream);
  }

  Future<void> _handleRequest(HttpRequest request) async {
    try {
      if (request.method != 'GET' && request.method != 'HEAD') {
        request.response.statusCode = HttpStatus.methodNotAllowed;
        request.response.headers.set(HttpHeaders.allowHeader, 'GET, HEAD');
        await request.response.close();
        return;
      }

      // GLITCH
      final target = request.uri.queryParameters['url'];
      final token = _routeOwnerGlitch(target);
      final session = _sessions[token];
      final upstream = session?.routesGlitch.targets[target];
      if (session == null || token == null || upstream == null ||
          request.uri.pathSegments.length != 2 ||
          request.uri.pathSegments.first != session.routesGlitch.access ||
          session.isExpired) {
        _removeExpiredSessions();
        request.response.statusCode = HttpStatus.notFound;
        await request.response.close();
        return;
      }
      _validatedUpstream(upstream); // GLITCH
      session.touch();

      if (session.inputGlitch case final input?) {
        await _serveInputGlitch(request, token, input, upstream);
        return;
      }

      // GLITCH
      if (await session.keyGlitch.serve(request, upstream)) return;
      if (await _serveWarmGlitch(request, token, session, upstream)) {
        return; // GLITCH
      }

      // GLITCH
      if (!session.stoppedGlitch &&
          await _prefetch.serve(
            request,
            token,
            upstream,
            path: request.uri.pathSegments.last,
            segments: session.segments,
            headers: session.headers,
            contentTypeForPath: _contentTypeForPath,
          )) {
        return;
      }

      final upstreamRequest = hlsUpstreamRequestGlitch(
        request,
        upstream,
      ); // GLITCH
      HlsProxyService._copyRequestHeaders(
        session.headers,
        upstreamRequest.headers,
      );
      upstreamRequest.headers[HttpHeaders.acceptEncodingHeader] = 'identity';
      final range = request.headers.value(HttpHeaders.rangeHeader);
      if (range != null && range != 'bytes=0-') {
        // GLITCH
        upstreamRequest.headers[HttpHeaders.rangeHeader] = range;
      }

      final upstreamResponse = await _client
          .send(upstreamRequest)
          .timeout(hlsRequestTimeoutGlitch); // GLITCH
      final upstreamStreamGlitch = upstreamResponse.stream.timeout(
        hlsRequestTimeoutGlitch,
      ); // GLITCH
      request.response.statusCode = upstreamResponse.statusCode;
      HlsProxyService._copyHeaders(
        upstreamResponse.headers,
        request.response.headers,
      );

      final isPlaylist = request.uri.pathSegments.last.endsWith('.m3u8');
      if (request.method == 'HEAD') {
        request.response.headers.contentType = isPlaylist
            ? ContentType('application', 'vnd.apple.mpegurl', charset: 'utf-8')
            : _contentTypeForPath(request.uri.pathSegments.last);
        if (!isPlaylist && upstreamResponse.contentLength != null) {
          request.response.contentLength = upstreamResponse.contentLength!;
        }
        unawaited(upstreamResponse.stream.listen(null).cancel());
        await request.response.close();
        return;
      }

      if (isPlaylist &&
          upstreamResponse.statusCode >= 200 &&
          upstreamResponse.statusCode < 300) {
        final bytes = await HlsProxyService._readLimited(
          upstreamStreamGlitch, // GLITCH
          HlsProxyService._maxPlaylistBytes,
        );
        _servePlaylistGlitch(
          // GLITCH
          request,
          token,
          session,
          upstream,
          _preparePlaylistGlitch(
            token,
            session,
            upstream,
            upstreamResponse,
            bytes,
          ),
        );
      } else {
        request.response.headers.contentType = _contentTypeForPath(
          request.uri.pathSegments.last,
        );
        if (upstreamResponse.contentLength != null) {
          request.response.contentLength = upstreamResponse.contentLength!;
        }
        await request.response.addStream(upstreamStreamGlitch); // GLITCH
      }
      await request.response.close();
    } on FormatException {
      await HlsProxyService._sendBadGateway(request.response);
    } on StateError {
      await HlsProxyService._sendBadGateway(request.response);
    } on http.ClientException {
      await HlsProxyService._sendBadGateway(request.response);
    } on SocketException {
      await HlsProxyService._sendBadGateway(request.response);
    } catch (_) {
      // GLITCH
      await HlsProxyService._sendBadGateway(request.response);
    }
  }

  String _buildUrl(
    int port, // GLITCH
    String token,
    Uri upstream,
    HlsProxyResourceType type,
  ) {
    final session = _sessions[token]!; // GLITCH
    return Uri(
      scheme: 'http',
      host: InternetAddress.loopbackIPv4.address,
      port: port, // GLITCH
      pathSegments: [session.routesGlitch.access, _fileNameFor(type)], // GLITCH
      queryParameters: {'url': session.routesGlitch.register(upstream)},
    ).toString();
  }

  Uri _validatedUpstream(Uri uri) { // GLITCH
    if (!uri.hasAuthority || (uri.scheme != 'http' && uri.scheme != 'https')) {
      throw const FormatException('Only HTTP(S) URLs can be proxied');
    }
    return uri;
  }

  void _removeExpiredSessions() {
    _sessions.removeWhere((token, session) {
      if (!session.isExpired) return false;
      session.inputGlitch?.close();
      _prefetch.forget(token);
      return true;
    });
  }

  void _reopenGlitch(String token, _HlsProxySession session, Uri upstream) {
    if (session.playlistsGlitch.isEmpty) return;
    final old = Map.of(session.playlistsGlitch);
    session.playlistsGlitch.clear();
    session.warmGlitch = (
      upstream: upstream,
      result: _warmPlaylistGlitch(token, session, upstream).then((fresh) {
        if (fresh != null) return fresh;
        session.playlistsGlitch.addAll(old);
        return old[upstream];
      }),
    );
  }

  void _warmGlitch(String token, Uri upstream) {
    final session = _sessions[token]!;
    session.warmGlitch = (
      upstream: upstream,
      result: _warmPlaylistGlitch(token, session, upstream),
    );
  }

  Future<_PreparedPlaylistGlitch?> _warmPlaylistGlitch(
    String token,
    _HlsProxySession session,
    Uri upstream,
  ) async {
    try {
      final response = await _getGlitch(
        upstream,
        session.headers,
        HlsProxyService._maxPlaylistBytes,
      );
      if (response.statusCode < 200 || response.statusCode >= 300) return null;
      return _preparePlaylistGlitch(
        token,
        session,
        upstream,
        response,
        response.bodyBytes,
      );
    } catch (_) {
      return null;
    }
  }

  Future<http.Response> _getGlitch(
    Uri uri,
    Map<String, String> headers,
    int limit,
  ) async {
    final request = http.Request('GET', uri);
    HlsProxyService._copyRequestHeaders(headers, request.headers);
    request.headers[HttpHeaders.acceptEncodingHeader] = 'identity';
    final response = await _client
        .send(request)
        .timeout(hlsRequestTimeoutGlitch);
    final bytes = await HlsProxyService._readLimited(
      response.stream.timeout(hlsRequestTimeoutGlitch),
      limit,
    );
    return http.Response.bytes(
      bytes,
      response.statusCode,
      request: response.request,
      headers: response.headers,
    );
  }

  _PreparedPlaylistGlitch _preparePlaylistGlitch(
    String token,
    _HlsProxySession session,
    Uri upstream,
    http.BaseResponse response,
    List<int> bytes,
  ) {
    final body = utf8.decode(bytes, allowMalformed: true);
    final effectiveUri = response.request?.url ?? upstream;
    if (session.keyGlitch.key != null) {
      return _rewriteGlitch(token, response, body, effectiveUri);
    }
    for (final match in RegExp(
      r'^#EXT-X-(?:SESSION-)?KEY:.*?URI="([^"]+)"',
      multiLine: true,
    ).allMatches(body)) {
      final key = effectiveUri.resolve(match.group(1)!);
      if (key.scheme != 'http' && key.scheme != 'https') continue;
      if (session.keyGlitch.of(key) != null) continue;
      session.keysGlitch[key] ??= _getGlitch(key, session.headers, 64 * 1024)
          .then(
            (r) => r.statusCode == 200 ? r.bodyBytes : null,
            onError: (Object _) => null,
          );
    }
    return _rewriteGlitch(token, response, body, effectiveUri);
  }

  _PreparedPlaylistGlitch _rewriteGlitch(
    String token,
    http.BaseResponse response,
    String body,
    Uri effectiveUri,
  ) {
    final rewritten = rewriteHlsPlaylist(
      body,
      effectiveUri,
      (target, type) => _buildUrl(_listenerGlitch.port, token, target, type),
    );
    return (
      statusCode: response.statusCode,
      headers: response.headers,
      parsed: HlsPrefetchGlitch.playlist(body, effectiveUri),
      output: utf8.encode(rewritten),
      port: _listenerGlitch.port,
      access: _sessions[token]!.routesGlitch.access,
      replay:
          response.statusCode == 200 &&
          RegExp(
            r'^#EXT-X-(?:ENDLIST|STREAM-INF|MEDIA:|PLAYLIST-TYPE:VOD)',
            multiLine: true,
          ).hasMatch(body),
    );
  }

  void _servePlaylistGlitch(
    HttpRequest request,
    String token,
    _HlsProxySession session,
    Uri upstream,
    _PreparedPlaylistGlitch prepared,
  ) {
    prepared = _rebasePlaylistGlitch(prepared, token); // GLITCH
    final kept = session.playlistsGlitch;
    if (prepared.replay) {
      if (!kept.containsKey(upstream) && kept.length >= _maxPlaylistsGlitch) {
        kept.remove(kept.keys.first);
      }
      kept[upstream] = prepared;
    }
    session.segments = prepared.parsed.segments;
    if (!session.stoppedGlitch) {
      _prefetch.remember(
        token,
        prepared.parsed.segments,
        prepared.parsed.durations,
        session.headers,
        start: session.startGlitch,
      );
    }
    request.response.headers
      ..removeAll(HttpHeaders.contentEncodingHeader)
      ..contentType = ContentType(
        'application',
        'vnd.apple.mpegurl',
        charset: 'utf-8',
      )
      ..contentLength = prepared.output.length;
    request.response.add(prepared.output);
  }

  Future<bool> _serveWarmGlitch(
    HttpRequest request,
    String token,
    _HlsProxySession session,
    Uri upstream,
  ) async {
    if (request.method != 'GET') return false;
    if (session.keysGlitch[upstream] case final pending?) {
      final bytes = await pending;
      if (bytes == null) {
        session.keysGlitch.remove(upstream);
        return false;
      }
      request.response.headers.contentType = ContentType.binary;
      request.response.contentLength = bytes.length;
      request.response.add(bytes);
      await request.response.close();
      return true;
    }
    final warm = session.warmGlitch;
    _PreparedPlaylistGlitch? prepared;
    if (warm != null && warm.upstream == upstream) {
      session.warmGlitch = null;
      prepared = await warm.result;
    }
    prepared ??= session.playlistsGlitch[upstream];
    if (prepared == null) return false;
    request.response.statusCode = prepared.statusCode;
    HlsProxyService._copyHeaders(prepared.headers, request.response.headers);
    _servePlaylistGlitch(request, token, session, upstream, prepared);
    await request.response.close();
    return true;
  }

  static void _copyHeaders(
    Map<String, String> upstream,
    HttpHeaders downstream,
  ) {
    const skipped = {
      HttpHeaders.connectionHeader,
      HttpHeaders.contentEncodingHeader,
      HttpHeaders.contentLengthHeader,
      HttpHeaders.contentTypeHeader,
      'keep-alive',
      HttpHeaders.setCookieHeader,
      HttpHeaders.transferEncodingHeader,
    };
    for (final entry in upstream.entries) {
      if (!skipped.contains(entry.key.toLowerCase())) {
        downstream.set(entry.key, entry.value);
      }
    }
  }

  static void _copyRequestHeaders(
    Map<String, String> source,
    Map<String, String> destination,
  ) {
    const skipped = {
      HttpHeaders.acceptEncodingHeader,
      HttpHeaders.connectionHeader,
      HttpHeaders.contentLengthHeader,
      HttpHeaders.hostHeader,
      'keep-alive',
      HttpHeaders.transferEncodingHeader,
    };
    for (final entry in source.entries) {
      if (!skipped.contains(entry.key.toLowerCase())) {
        destination[entry.key] = entry.value;
      }
    }
  }

  static Future<List<int>> _readLimited(
    Stream<List<int>> stream,
    int maximumBytes,
  ) async {
    final output = BytesBuilder(copy: false);
    await for (final chunk in stream) {
      if (output.length + chunk.length > maximumBytes) {
        throw StateError('HLS playlist is too large');
      }
      output.add(chunk);
    }
    return output.takeBytes();
  }

  static Future<void> _sendBadGateway(HttpResponse response) async {
    try {
      response.statusCode = HttpStatus.badGateway;
      response.headers.contentType = ContentType.text;
      response.write('Unable to load the HLS resource');
    } on StateError {
      // The upstream stream can fail after headers have already been sent.
      // Closing the local response is the only safe recovery at that point.
    }
    await response.close().catchError((_) {}); // GLITCH
  }
}

class _HlsProxySession {
  _HlsProxySession(this.headers, this.keyGlitch, this.startGlitch)
    : _lastUsed = DateTime.now(); // GLITCH

  final Map<String, String> headers;
  final HlsKeyGlitch keyGlitch; // GLITCH
  HlsInputGlitch? inputGlitch; // GLITCH
  Duration startGlitch; // GLITCH
  Object? ownerGlitch; // GLITCH
  bool stoppedGlitch = false; // GLITCH
  final routesGlitch = _HlsRoutesGlitch(); // GLITCH
  List<Uri> segments = []; // GLITCH
  ({Uri upstream, Future<_PreparedPlaylistGlitch?> result})? warmGlitch; // GLITCH
  final keysGlitch = <Uri, Future<Uint8List?>>{};
  final playlistsGlitch = <Uri, _PreparedPlaylistGlitch>{}; // GLITCH
  DateTime _lastUsed;

  bool get isExpired =>
      DateTime.now().difference(_lastUsed) > HlsProxyService._sessionLifetime;

  void touch() => _lastUsed = DateTime.now();
}

String _fileNameFor(HlsProxyResourceType type) => switch (type) {
  HlsProxyResourceType.playlist => 'playlist.m3u8',
  HlsProxyResourceType.fmp4 => 'segment.mp4',
  HlsProxyResourceType.transportStream => 'segment.ts',
  HlsProxyResourceType.subtitle => 'subtitle.vtt',
  HlsProxyResourceType.key => 'key.bin',
};

ContentType _contentTypeForPath(String path) {
  if (path.endsWith('.m3u8')) {
    return ContentType('application', 'vnd.apple.mpegurl', charset: 'utf-8');
  }
  if (path.endsWith('.mp4')) return ContentType('video', 'mp4');
  if (path.endsWith('.ts')) return ContentType('video', 'mp2t');
  if (path.endsWith('.vtt')) {
    return ContentType('text', 'vtt', charset: 'utf-8');
  }
  return ContentType.binary;
}

// GLITCH
typedef _PreparedPlaylistGlitch = ({
  int statusCode,
  Map<String, String> headers,
  ({List<Uri> segments, List<double> durations}) parsed,
  List<int> output,
  int port,
  String access,
  bool replay,
});

const _maxPlaylistsGlitch = 16;

// GLITCH
const hlsRequestTimeoutGlitch = Duration(seconds: 30);

http.AbortableRequest hlsUpstreamRequestGlitch(
  HttpRequest downstream,
  Uri upstream,
) {
  final cancelled = Completer<void>();
  void cancel() {
    if (!cancelled.isCompleted) cancelled.complete();
  }

  unawaited(
    downstream.response.done.then(
      (_) => cancel(),
      onError: (Object _) => cancel(),
    ),
  );
  return http.AbortableRequest(
    downstream.method,
    upstream,
    abortTrigger: cancelled.future,
  );
}

class HlsPrefetchGlitch {
  HlsPrefetchGlitch(
    this.client, {
    this.maxBytes = 16 * 1024 * 1024,
    this.aheadSeconds = 30,
    this.concurrency = 6,
    this.maxAhead = 24,
    this.maxSegmentBytes = 8 * 1024 * 1024,
    this.store,
    this.diskBytes = 2 * 1024 * 1024 * 1024,
  });

  factory HlsPrefetchGlitch.disk(http.Client client) {
    final store = Directory('${Directory.systemTemp.path}/glitch_hls');
    try {
      if (store.existsSync()) store.deleteSync(recursive: true);
    } on FileSystemException {
      return HlsPrefetchGlitch(client);
    }
    return HlsPrefetchGlitch(client, store: store);
  }

  final http.Client client;
  final int maxBytes;
  final double aheadSeconds;
  final int concurrency;
  final int maxAhead;
  final int maxSegmentBytes;
  final Directory? store;
  final int diskBytes;
  final _sessions = <String, _HlsSession>{};
  final _entries = <String, _HlsEntry>{};
  static const _maxSessions = 32;

  int get _disk => _entries.values.fold(0, (sum, e) => sum + e.size);

  static ({List<Uri> segments, List<double> durations}) playlist(
    String body,
    Uri base,
  ) {
    if (!body.contains('#EXT-X-ENDLIST') ||
        body.contains('#EXT-X-BYTERANGE') ||
        body.contains('#EXT-X-PART:')) {
      return (segments: const [], durations: const []);
    }
    final segments = <Uri>[], durations = <double>[];
    double? pending;
    for (final raw in const LineSplitter().convert(body)) {
      final line = raw.trim();
      if (line.startsWith('#EXTINF:')) {
        pending = double.tryParse(line.substring(8).split(',').first.trim());
      } else if (line.isNotEmpty && !line.startsWith('#')) {
        final uri = base.resolve(line);
        if (uri.scheme == 'http' || uri.scheme == 'https') {
          segments.add(uri);
          durations.add(pending ?? 0);
        }
        pending = null;
      }
    }
    return (segments: segments, durations: durations);
  }

  void remember(
    String session,
    List<Uri> segments,
    List<double> durations,
    Map<String, String> headers, {
    Duration start = Duration.zero,
  }) {
    if (segments.isEmpty) {
      forget(session);
      return;
    }
    while (_sessions.length >= _maxSessions &&
        !_sessions.containsKey(session)) {
      forget(_sessions.keys.first);
    }
    final previous = _sessions.remove(session);
    if (store != null) _sessions.keys.toList().forEach(forget);
    final state = _HlsSession(segments, durations, headers);
    if (start > Duration.zero &&
        durations.length == segments.length &&
        durations.every((duration) => duration.isFinite && duration > 0)) {
      var remaining = start.inMicroseconds / Duration.microsecondsPerSecond;
      var index = 0;
      while (index < segments.length - 1 && remaining >= durations[index]) {
        remaining -= durations[index++];
      }
      state.cursor = index - 1;
    }
    if (previous != null &&
        previous.segments.length == segments.length &&
        segments.indexed.every(
          (item) => previous.segments[item.$1] == item.$2,
        )) {
      state.cursor = previous.cursor;
      state.variant = previous.variant;
      state.read = previous.read;
      state.others = previous.others;
    } else if (previous != null) {
      state.variant = previous.variant + 1;
      state.others = [
        previous,
        ...previous.others.where((o) => o.segments.first != segments.first),
      ].take(8).toList();
      previous.others = const [];
    }
    _sessions[session] = state;
    _schedule(session);
  }

  void forget(String session) {
    _sessions.remove(session);
    for (final key
        in _entries.keys.where((k) => k.startsWith('$session:')).toList()) {
      _entries.remove(key)!.abort();
    }
    final directory = _directory(session);
    if (directory != null) {
      unawaited(
        directory.delete(recursive: true).then((_) {}, onError: (Object _) {}),
      );
    }
  }

  void forgetAll() => _sessions.keys.toList().forEach(forget);

  Directory? _directory(String session) => store == null
      ? null
      : Directory('${store!.path}/${Uri.encodeComponent(session)}');

  Future<bool> serve(
    HttpRequest request,
    String session,
    Uri upstream, {
    required String path,
    required Map<String, String> headers,
    required ContentType Function(String path) contentTypeForPath,
    List<Uri> segments = const [],
  }) async {
    final range = request.headers.value(HttpHeaders.rangeHeader);
    if (path.endsWith('.m3u8') ||
        request.method != 'GET' ||
        (range != null && range != 'bytes=0-')) {
      return false;
    }
    if (!_sessions.containsKey(session) && segments.isNotEmpty) {
      remember(session, segments, const [], headers);
    }
    final current = _sessions[session];
    if (current == null) return false;
    final other = current.read || current.segments.contains(upstream)
        ? null
        : current.others
              .where((o) => o.segments.indexOf(upstream) > 0)
              .firstOrNull;
    if (other != null) {
      remember(session, other.segments, other.durations, other.headers);
    }
    final state = _sessions[session]!;
    final index = state.segments.indexOf(upstream);
    if (index < 0) return false;
    if (index > 0) state.read = true;
    _advance(session, index);
    final key = _key(session, upstream);
    var entry = _entries[key];
    if (entry?.serving == true) return false;
    if (entry == null || entry.failed) {
      if (entry != null) _entries.remove(key);
      entry = _start(session, index);
    }
    final response = request.response;
    response.headers.contentType = contentTypeForPath(path);
    final (started, ok) = await entry.pipe(response);
    if (entry.file == null && identical(_entries[key], entry)) {
      _entries.remove(key);
    }
    _schedule(session);
    if (!started) {
      response.contentLength = -1;
      return false;
    }
    if (ok) await response.close();
    return true;
  }

  String _key(String session, Uri uri) => '$session:$uri';

  void _advance(String session, int index) {
    final state = _sessions[session]!;
    final steady =
        store != null && index >= state.cursor && index <= state.cursor + 2;
    state.cursor = index;
    final last = index + state.window(index + 1, aheadSeconds, maxAhead);
    for (final key
        in _entries.keys.where((k) => k.startsWith('$session:')).toList()) {
      final entry = _entries[key]!;
      if (entry.serving || entry.file != null || entry.spooling) continue;
      final behind = entry.index < index;
      final outside = !steady && entry.index > last;
      if (behind || outside) {
        _entries.remove(key)!.abort();
      }
    }
  }

  void _schedule(String session) {
    final state = _sessions[session];
    if (state == null) return;
    var active = 0, bytes = 0, disk = 0;
    for (final entry in _entries.values) {
      if (entry.serving && !entry.done) return;
      if (!entry.done) active++;
      bytes += entry.received.length;
      disk += entry.size;
    }
    if (active >= concurrency || bytes >= maxBytes) return;
    final start = state.cursor + 1;
    final limit = store != null
        ? state.segments.length
        : (start + state.window(start, aheadSeconds, maxAhead)).clamp(
            0,
            state.segments.length,
          );
    for (var i = start; i < limit; i++) {
      final key = _key(session, state.segments[i]);
      if (_entries.containsKey(key)) continue;
      if (disk >= diskBytes) {
        if (!_evict(session, state.cursor)) return;
        disk = _disk;
      }
      final entry = _start(session, i);
      if (!entry.done) active++;
      if (active >= concurrency) return;
    }
  }

  bool _evict(String session, int cursor) {
    final prefix = '$session:';
    String? oldest;
    for (final item in _entries.entries) {
      final entry = item.value;
      if (entry.file == null || !item.key.startsWith(prefix)) continue;
      if (entry.index >= cursor) continue;
      if (oldest == null || entry.index < _entries[oldest]!.index) {
        oldest = item.key;
      }
    }
    if (oldest == null) return false;
    _entries.remove(oldest)!.abort();
    return true;
  }

  _HlsEntry _start(String session, int index) {
    final state = _sessions[session]!;
    final uri = state.segments[index];
    final entry = _HlsEntry(index, uri, maxSegmentBytes);
    _entries[_key(session, uri)] = entry;
    unawaited(
      _fetch(
        entry,
        state.headers,
        store == null
            ? null
            : File(
                '${_directory(session)!.path}/$index'
                '${state.variant == 0 ? '' : '.${state.variant}'}',
              ),
      ).whenComplete(() => _schedule(session)),
    );
    return entry;
  }

  Future<void> _fetch(
    _HlsEntry entry,
    Map<String, String> headers, [
    File? target,
  ]) async {
    StreamIterator<List<int>>? stream;
    final deadline = Timer(const Duration(seconds: 30), () {
      if (!entry.serving) entry.abort();
    });
    try {
      final request = http.AbortableRequest(
        'GET',
        entry.uri,
        abortTrigger: entry.aborted.future,
      )..headers.addAll(headers);
      request.headers.removeWhere(
        (k, _) => const {
          'range',
          'host',
          'connection',
          'content-length',
          'accept-encoding',
        }.contains(k.toLowerCase()),
      );
      request.headers['Accept-Encoding'] = 'identity';
      final response = await client
          .send(request)
          .timeout(hlsRequestTimeoutGlitch);
      if (response.statusCode != 200 ||
          (!entry.serving && (response.contentLength ?? 0) > maxSegmentBytes)) {
        await response.stream.listen(null).cancel();
        entry.finish(failed: true);
        return;
      }
      entry.acceptHeaders(response.contentLength);
      stream = StreamIterator(response.stream.timeout(hlsRequestTimeoutGlitch));
      while (await stream.moveNext()) {
        if (entry.serving) {
          await entry.forward(stream);
          break;
        }
        if (!entry.add(stream.current)) {
          entry.finish(failed: true);
          return;
        }
      }
      final length = response.contentLength;
      final failed =
          entry.totalReceived == 0 ||
          (length != null && entry.totalReceived != length);
      if (!failed && !entry.serving && !entry.done && target != null) {
        await entry.spool(target);
      }
      entry.finish(failed: failed);
    } catch (_) {
      entry.finish(failed: true);
    } finally {
      deadline.cancel();
      if (!entry.aborted.isCompleted) entry.aborted.complete();
      await stream?.cancel();
    }
  }
}

class _HlsSession {
  _HlsSession(this.segments, this.durations, this.headers);
  final List<Uri> segments;
  final List<double> durations;
  final Map<String, String> headers;
  int cursor = -1;
  int variant = 0;
  bool read = false;
  List<_HlsSession> others = const [];

  int window(int from, double seconds, int max) {
    var count = 0, total = 0.0;
    for (var i = from.clamp(0, segments.length); i < segments.length; i++) {
      if (count >= max || total >= seconds) break;
      total += i < durations.length && durations[i] > 0 ? durations[i] : 1;
      count++;
    }
    return count < 2 ? 2 : count;
  }
}

class _HlsEntry {
  _HlsEntry(this.index, this.uri, this.limit);
  final int index;
  final Uri uri;
  final int limit;
  final received = BytesBuilder(copy: false);
  final aborted = Completer<void>();
  final completed = Completer<void>();
  final _headersReady = Completer<void>();
  final _forwardReady = Completer<void>();
  HttpResponse? _response;
  int? contentLength;
  int totalReceived = 0;
  bool done = false;
  bool failed = false;
  File? file;
  int size = 0;
  bool spooling = false;
  bool get serving => _response != null;

  Future<void> spool(File target) async {
    final bytes = received.toBytes();
    spooling = true;
    try {
      await target.parent.create(recursive: true);
      await target.writeAsBytes(bytes);
    } on FileSystemException {
      spooling = false;
      return;
    }
    spooling = false;
    if (done) {
      target.delete().then((_) {}, onError: (Object _) {});
      return;
    }
    received.clear();
    file = target;
    size = bytes.length;
  }

  void acceptHeaders(int? length) {
    contentLength = length;
    if (!_headersReady.isCompleted) _headersReady.complete();
  }

  bool add(List<int> chunk) {
    if (done) return false;
    totalReceived += chunk.length;
    if (received.length + chunk.length > limit) return false;
    received.add(chunk);
    return true;
  }

  Future<void> forward(StreamIterator<List<int>> stream) async {
    await _forwardReady.future;
    if (done) return;
    Stream<List<int>> remaining() async* {
      do {
        if (done) return;
        totalReceived += stream.current.length;
        yield stream.current;
      } while (await stream.moveNext());
    }

    await _response!.addStream(remaining());
  }

  void finish({required bool failed}) {
    if (done) return;
    done = true;
    this.failed = failed;
    if (failed) received.clear();
    if (!_headersReady.isCompleted) _headersReady.complete();
    if (!_forwardReady.isCompleted) _forwardReady.complete();
    completed.complete();
  }

  void abort() {
    if (!aborted.isCompleted) aborted.complete();
    if (file case final stored?) {
      file = null;
      size = 0;
      stored.delete().then((_) {}, onError: (Object _) {});
    }
    finish(failed: true);
  }

  Future<(bool, bool)> pipe(HttpResponse response) async {
    if (done) {
      if (failed) return (false, false);
      if (file case final stored?) {
        response.contentLength = size;
        try {
          await response.addStream(stored.openRead());
          return (true, true);
        } catch (_) {
          abort();
          return (true, false);
        }
      }
      response.contentLength = totalReceived;
      response.add(received.takeBytes());
      return (true, true);
    }
    _response = response;
    unawaited(
      response.done.then((_) => abort(), onError: (Object _) => abort()),
    );
    await _headersReady.future;
    if (failed) return (false, false);
    if (contentLength case final length?) response.contentLength = length;
    response.bufferOutput = false;
    response.add(received.takeBytes());
    try {
      await response.flush();
      if (!_forwardReady.isCompleted) _forwardReady.complete();
      await completed.future;
      if (failed) {
        final socket = await response.detachSocket();
        socket.destroy();
      }
      return (true, !failed);
    } catch (_) {
      abort();
      return (true, false);
    }
  }
}

// GLITCH
final hlsClientGlitch = GlitchCertificateClient(
  (ignoreErrors, exitPort) => IOClient(
    glitchConfigureCertificateValidation(
      HttpClient()
        ..findProxy = exitFindProxyGlitch(exitPort)
        ..idleTimeout = const Duration(seconds: 120),
      ignoreErrors,
    ),
  ),
);
