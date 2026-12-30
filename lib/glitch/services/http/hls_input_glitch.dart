part of '../../../services/http/hls_proxy.dart';

class HlsInputGlitch {
  HlsInputGlitch(
    String url,
    List<dynamic> playlists,
    Map<dynamic, dynamic> headers, {
    MediaRequestGlitch? client,
  }) : entry = mediaUriGlitch(url),
       client = client ?? MediaRequestGlitch() {
    if (playlists.isEmpty || playlists.length > 16 || headers.length > 16) {
      throw const FormatException('Invalid HLS input count');
    }
    for (final item in headers.entries) {
      final origin = mediaUriGlitch(item.key as String);
      if (origin.toString() != origin.origin || item.value is! Map) {
        throw const FormatException('Invalid HLS header origin');
      }
      headersByOrigin[origin.origin] = mediaHeadersGlitch(
        Map<String, String>.from(item.value as Map),
      );
    }
    for (final item in playlists) {
      if (item is! Map || item['url'] is! String || item['body'] is! String) {
        throw const FormatException('Invalid HLS input');
      }
      final uri = mediaUriGlitch(item['url'] as String);
      if (bodies.containsKey(uri)) {
        throw const FormatException('Duplicate HLS input');
      }
      add(uri, item['body'] as String);
    }
    if (!bodies.containsKey(entry)) {
      throw const FormatException('Missing HLS entry');
    }
    allowed[entry] = HlsProxyResourceType.playlist;
  }

  final owners = Set<Object>.identity();
  final Uri entry;
  final MediaRequestGlitch client;
  final headersByOrigin = <String, Map<String, String>>{};
  final bodies = <Uri, String>{};
  final allowed = <Uri, HlsProxyResourceType>{};
  int _responses = 0;
  int _bytes = 0;
  int _referenceBytes = 0;
  int get retainedBytes => _bytes + _referenceBytes;
  bool _closed = false;
  int? source;
  Timer? expiry;
  Map<Uri, Future<(String?, List<int>)?>>? _audio;

  void _primeAudio() {
    if (_audio != null) return;
    final audio = _audio = {};
    final master = bodies[entry]!;
    if (!master.contains('#EXT-X-MEDIA:')) return;
    final seen = <Uri>{};
    for (final line in const LineSplitter().convert(master)) {
      if (!line.startsWith('#EXT-X-MEDIA:') ||
          !RegExp(r'[:,]TYPE=AUDIO(?:,|$)').hasMatch(line)) {
        continue;
      }
      final reference = RegExp(r'[:,]URI="([^"]+)"').firstMatch(line)?[1];
      if (reference == null) continue;
      final playlist = entry.resolve(reference);
      final body = bodies[playlist];
      if (body == null ||
          !seen.add(playlist) ||
          !body.contains('#EXT-X-ENDLIST') ||
          body.contains('#EXT-X-BYTERANGE')) {
        continue;
      }
      for (final name
          in const LineSplitter().convert(body).map((s) => s.trim())) {
        if (name.isEmpty || name.startsWith('#')) continue;
        final segment = playlist.resolve(name);
        final type = allowed[segment];
        if (type == HlsProxyResourceType.transportStream ||
            type == HlsProxyResourceType.fmp4) {
          audio.putIfAbsent(segment, () => _readAudio(segment));
        }
        break;
      }
      if (audio.length == 2) break;
    }
  }

  Future<(String?, List<int>)?> _readAudio(Uri uri) async {
    try {
      final response = await client.get(uri, headersByOrigin);
      const limit = 512 * 1024;
      final bytes = await HlsProxyService._readLimited(response.stream, limit);
      return response.statusCode == 200 && bytes.isNotEmpty
          ? (response.headers['content-type'], bytes)
          : null;
    } catch (_) {
      return null;
    }
  }

  String add(Uri uri, String body) {
    if (body.length > 4 * 1024 * 1024) {
      throw const FormatException('HLS playlist too large');
    }
    final bytes = utf8.encode(body).length;
    final previousBytes = bodies[uri] == null
        ? 0
        : utf8.encode(bodies[uri]!).length;
    if (_closed ||
        bytes > 4 * 1024 * 1024 ||
        _bytes - previousBytes + bytes > 8 * 1024 * 1024 ||
        (bodies.length >= 16 && !bodies.containsKey(uri))) {
      throw const FormatException('HLS input limit exceeded');
    }
    if (!body.startsWith('#EXTM3U\n') && !body.startsWith('#EXTM3U\r\n')) {
      throw const FormatException('Invalid HLS playlist');
    }
    final master =
        body.contains('#EXT-X-STREAM-INF:') || body.contains('#EXT-X-MEDIA:');
    if (!master && !body.contains('#EXT-X-ENDLIST')) {
      throw const FormatException('Supplied HLS must be a VOD snapshot');
    }
    for (final line in const LineSplitter().convert(body)) {
      final trimmed = line.trim();
      if (trimmed.isEmpty) continue;
      if (!trimmed.startsWith('#')) {
        mediaUriGlitch(uri.resolve(trimmed).toString());
      } else {
        if (trimmed.startsWith('#EXT-X-DEFINE:') ||
            trimmed.startsWith('#EXT-X-CONTENT-STEERING:')) {
          throw const FormatException('Unsupported HLS reference');
        }
        final references = RegExp(r'URI="([^"]+)"').allMatches(line).toList();
        if (RegExp(
              r'\bURI\s*=',
              caseSensitive: false,
            ).allMatches(line).length !=
            references.length) {
          throw const FormatException('Invalid HLS reference');
        }
        for (final reference in references) {
          mediaUriGlitch(uri.resolve(reference[1]!).toString());
        }
      }
    }
    final found = <Uri, HlsProxyResourceType>{};
    var referenceBytes = 0, addedBytes = 0, addedCount = 0;
    rewriteHlsPlaylist(body, uri, (target, type) {
      final url = target.toString();
      if (url.length > 8192) throw StateError('HLS address too long');
      final size = utf8.encode(url).length;
      referenceBytes += size;
      if (referenceBytes > 8 * 1024 * 1024) {
        throw StateError('HLS references too large');
      }
      if (!allowed.containsKey(target) && !found.containsKey(target)) {
        addedCount++;
        addedBytes += size;
      }
      found[target] = type;
      return url;
    });
    if (allowed.length + addedCount > 10000) {
      throw const FormatException('Too many HLS resources');
    }
    if (_referenceBytes + addedBytes > 8 * 1024 * 1024) {
      throw const FormatException('HLS references too large');
    }
    _referenceBytes += addedBytes;
    _bytes += bytes - previousBytes;
    bodies[uri] = body;
    allowed.addAll(found);
    return body;
  }

  void close() {
    _closed = true;
    expiry?.cancel();
    client.close();
    _audio?.clear();
    bodies.clear();
    allowed.clear();
    headersByOrigin.clear();
  }
}

extension HlsInputServiceGlitch on HlsProxyService {
  void _trimInputsGlitch(String keeping) {
    int bytes() => _sessions.values.fold(
      0,
      (sum, session) => sum + (session.inputGlitch?.retainedBytes ?? 0),
    );
    while (bytes() > 32 * 1024 * 1024) {
      final oldest = _sessions.entries.firstWhere(
        (entry) => entry.key != keeping && entry.value.inputGlitch != null,
      );
      _sessions.remove(oldest.key)?.inputGlitch?.close();
    }
  }

  FutureOr<bool> releasePlaylistUrlGlitch(String url) {
    if (askHlsOwnerGlitch<bool>('release', [url]) case final owned?) {
      return owned;
    }
    final uri = Uri.tryParse(url);
    if (uri == null || !_isPlaylistGlitch(uri)) return false;
    final token = uri.pathSegments.first;
    final input = _sessions[token]?.inputGlitch;
    if (input == null) return false;
    _sessions.remove(token);
    input.close();
    return true;
  }

  Future<String> createPlaylistUrlGlitch(
    String entry,
    List<dynamic> playlists,
    Map<dynamic, dynamic> headers, {
    MediaRequestGlitch? client,
  }) async {
    try {
      mediaDirectGlitch();
      return await (askHlsOwnerGlitch<String>('input', [
            entry,
            playlists,
            headers,
            mediaSourceGlitch,
          ]) ??
          registerPlaylistUrlGlitch(
            entry,
            playlists,
            headers,
            client: client,
            source: mediaSourceGlitch,
          ));
    } catch (error) {
      client?.close();
      throw FormatException(
        'Unable to register HLS playlists: ${error is FormatException && error.source == null ? error.message : 'invalid input'}',
      );
    }
  }

  Future<String> registerPlaylistUrlGlitch(
    String entry,
    List<dynamic> playlists,
    Map<dynamic, dynamic> headers, {
    MediaRequestGlitch? client,
    int? source,
  }) async {
    HlsInputGlitch? input;
    try {
      input = HlsInputGlitch(entry, playlists, headers, client: client)
        ..source = source;
      final server = await _ensureServer();
      _removeExpiredSessions();
      while (_sessions.length >= HlsProxyService._maxSessions) {
        final token = _sessions.keys.first;
        _sessions.remove(token)?.inputGlitch?.close();
        _prefetch.forget(token);
      }
      final token = _createToken();
      final session = _HlsProxySession(
        const {},
        HlsKeyGlitch(const {}),
        Duration.zero,
      )..inputGlitch = input;
      _sessions[token] = session;
      _trimInputsGlitch(token);
      input.expiry = Timer(HlsProxyService._sessionLifetime, () {
        _sessions.remove(token)?.inputGlitch?.close();
      });
      return _buildUrl(
        server,
        token,
        input.entry,
        HlsProxyResourceType.playlist,
      );
    } catch (_) {
      input?.close();
      rethrow;
    }
  }

  Future<void> _serveInputGlitch(
    HttpRequest request,
    String token,
    HlsInputGlitch input,
    Uri upstream,
  ) async {
    final type = input.allowed[upstream];
    if (input._closed ||
        type == null ||
        input._responses >= 8 ||
        !mediaSourceDirectGlitch(input.source)) {
      request.response.statusCode = HttpStatus.notFound;
      await request.response.close();
      return;
    }
    input._responses++;
    try {
      var body = input.bodies[upstream];
      final range = request.headers.value(HttpHeaders.rangeHeader);
      if (request.method == 'GET' && upstream == input.entry) {
        input._primeAudio();
      }
      if (input._audio?.containsKey(upstream) == true &&
          body == null &&
          request.method == 'GET' &&
          (range == null || range == 'bytes=0-')) {
        final ready = await input._audio?.remove(upstream);
        if (input._closed || !mediaSourceDirectGlitch(input.source)) {
          request.response.statusCode = HttpStatus.notFound;
          await request.response.close();
          return;
        }
        if (ready case (final type, final bytes)) {
          if (type != null) request.response.headers.set('content-type', type);
          request.response.contentLength = bytes.length;
          request.response.add(bytes);
          await request.response.close();
          return;
        }
      }
      if (body == null) {
        final response = await input.client.get(
          upstream,
          input.headersByOrigin,
          method: request.method,
          range: type == HlsProxyResourceType.playlist ? null : range,
        );
        request.response.statusCode = response.statusCode;
        if (type == HlsProxyResourceType.playlist &&
            request.method == 'GET' &&
            response.statusCode == 200) {
          final bytes = await HlsProxyService._readLimited(
            response.stream,
            HlsProxyService._maxPlaylistBytes,
          );
          final effective = response.request!.url;
          body = input.add(effective, utf8.decode(bytes));
          _trimInputsGlitch(token);
          upstream = effective;
        } else {
          for (final name in const [
            'content-type',
            'content-range',
            'accept-ranges',
          ]) {
            final value = response.headers[name];
            if (value != null) request.response.headers.set(name, value);
          }
          if (response.contentLength != null) {
            request.response.contentLength = response.contentLength!;
          }
          await request.response.addStream(response.stream);
          await request.response.close();
          return;
        }
      }
      final rewritten = rewriteHlsPlaylist(body, upstream, (target, kind) {
        if (!input.allowed.containsKey(target)) {
          throw StateError('Unregistered HLS target');
        }
        return _buildUrl(_server!, token, target, kind);
      });
      final bytes = utf8.encode(rewritten);
      request.response.headers
        ..contentType = ContentType(
          'application',
          'vnd.apple.mpegurl',
          charset: 'utf-8',
        )
        ..contentLength = bytes.length;
      if (request.method == 'GET') request.response.add(bytes);
      await request.response.close();
    } finally {
      input._responses--;
    }
  }
}
