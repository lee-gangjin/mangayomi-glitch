import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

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
