part of '../../../services/http/hls_proxy.dart';

extension HlsHandleGlitch on HlsProxyService {
  bool _isPlaylistGlitch(Uri uri) =>
      uri.scheme == 'http' &&
      uri.host == '127.0.0.1' &&
      uri.port == _server?.port &&
      uri.pathSegments.length == 2 &&
      uri.pathSegments.last == 'playlist.m3u8';

  void claimPlaybackGlitch(
    Iterable<String?> urls,
    Object owner, {
    bool inputsOnly = false,
  }) {
    HlsInputGlitch? first;
    for (final uri in urls.nonNulls.map(Uri.tryParse).nonNulls) {
      if (!_isPlaylistGlitch(uri)) continue;
      final session = _sessions[uri.pathSegments.first];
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
    if (!_isPlaylistGlitch(uri)) return;
    final session = _sessions[uri.pathSegments.first];
    if (session == null || session.isExpired) return;
    if (session.startGlitch != start) _prefetch.forget(uri.pathSegments.first);
    session.startGlitch = start;
    final target = uri.queryParameters['url'];
    if (target == null) return;
    try {
      _reopenGlitch(
        uri.pathSegments.first,
        session,
        _validatedUpstream(
          utf8.decode(base64Url.decode(base64Url.normalize(target))),
        ),
      );
    } on FormatException {
      return;
    }
  }

  Future<void> _handleRequestGlitch(HttpRequest request) async {
    try {
      if (request.method != 'GET' && request.method != 'HEAD') {
        request.response.statusCode = HttpStatus.methodNotAllowed;
        request.response.headers.set(HttpHeaders.allowHeader, 'GET, HEAD');
        await request.response.close();
        return;
      }

      final segments = request.uri.pathSegments;
      final token = segments.isEmpty ? '' : segments.first;
      final session = _sessions[token];
      if (session == null || session.isExpired) {
        session?.inputGlitch?.close();
        _prefetch.forget(token); // GLITCH
        _sessions.remove(token);
        request.response.statusCode = HttpStatus.notFound;
        await request.response.close();
        return;
      }
      session.touch();

      final encodedTarget = request.uri.queryParameters['url'];
      if (encodedTarget == null) throw const FormatException('Missing URL');
      final upstream = _validatedUpstream(
        utf8.decode(base64Url.decode(base64Url.normalize(encodedTarget))),
      );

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
            path: segments.length >= 2 ? segments[1] : '',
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

      final isPlaylist = segments.length >= 2 && segments[1].endsWith('.m3u8');
      if (request.method == 'HEAD') {
        request.response.headers.contentType = isPlaylist
            ? ContentType('application', 'vnd.apple.mpegurl', charset: 'utf-8')
            : _contentTypeForPath(segments.length >= 2 ? segments[1] : '');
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
          segments.length >= 2 ? segments[1] : '',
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
}
