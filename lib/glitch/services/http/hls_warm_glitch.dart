part of '../../../services/http/hls_proxy.dart';

typedef _PreparedPlaylistGlitch = ({
  int statusCode,
  Map<String, String> headers,
  ({List<Uri> segments, List<double> durations}) parsed,
  List<int> output,
  bool replay,
});

const _maxPlaylistsGlitch = 16;

extension _HlsWarmGlitch on HlsProxyService {
  void _removeExpiredSessionsGlitch() {
    _sessions.removeWhere((token, session) {
      if (session.isExpired) session.inputGlitch?.close();
      if (session.isExpired) _prefetch.forget(token);
      return session.isExpired;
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
      (target, type) => _buildUrl(_server!, token, target, type),
    );
    return (
      statusCode: response.statusCode,
      headers: response.headers,
      parsed: HlsPrefetchGlitch.playlist(body, effectiveUri),
      output: utf8.encode(rewritten),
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
}
