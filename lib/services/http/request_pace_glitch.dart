import 'dart:async';

import 'package:http/http.dart';

class RequestPaceGlitch {
  RequestPaceGlitch(this.rules);

  final List<(int, Duration)> rules;
  final _starts = <Duration>[];

  Duration reserve(Duration now) {
    var start = now;
    for (final (count, period) in rules) {
      if (count <= 0 || _starts.length < count) continue;
      final free = _starts[_starts.length - count] + period;
      if (free > start) start = free;
    }
    _starts.add(start);
    if (_starts.length > 256) _starts.removeRange(0, 128);
    return start - now;
  }
}

typedef PaceAskGlitch = Future<(List<(int, Duration)>, bool)> Function(Uri url);
typedef BackupAskGlitch = Future<(Uri, Map<String, String>)?> Function(Uri url);
typedef SentAskGlitch =
    Future<(Uri, Map<String, String>, List<int>?)?> Function(
      Uri url,
      Future<void>? gone,
    );

class SourcePaceGlitch {
  SourcePaceGlitch(this._ask, [this._backup, this._sent]);

  static final _clock = Stopwatch()..start();
  static final _sources = <Object, SourcePaceGlitch>{};
  static final _owners = Expando<SourcePaceGlitch>();
  static Future<void>? _turn;

  final PaceAskGlitch _ask;
  final BackupAskGlitch? _backup;
  final SentAskGlitch? _sent;
  final _places = <(String, String), Future<RequestPaceGlitch?>>{};
  final _moved = <(String, String)>{};
  final _asking = <Uri, Future<(Uri, Map<String, String>, List<int>?)?>>{};
  final _paces = <String, RequestPaceGlitch>{};

  static Map<String, String> tie(
    Map<String, String> headers,
    Object key,
    PaceAskGlitch ask, [
    BackupAskGlitch? backup,
    SentAskGlitch? sent,
  ]) {
    _owners[headers] = _sources.putIfAbsent(
      key,
      () => SourcePaceGlitch(ask, backup, sent),
    );
    while (_sources.length > 32) {
      _sources.remove(_sources.keys.first);
    }
    return headers;
  }

  static SourcePaceGlitch? of(Map<String, String>? headers) =>
      headers == null ? null : _owners[headers];

  static Map<String, String> carry(
    Map<String, String>? from,
    Map<String, String> to,
  ) {
    _owners[to] = of(from);
    return to;
  }

  Future<RequestPaceGlitch?> _read(Uri url) async {
    final last = _turn;
    final done = Completer<void>();
    _turn = done.future;
    try {
      await last;
      return await _readNow(url);
    } finally {
      if (identical(_turn, done.future)) _turn = null;
      done.complete();
    }
  }

  Future<RequestPaceGlitch?> _readNow(Uri url) async {
    try {
      final (rules, moved) = await _ask(
        url,
      ).timeout(const Duration(seconds: 5));
      if (moved) _moved.add(_place(url));
      return rules.isEmpty
          ? null
          : _paces.putIfAbsent('$rules', () => RequestPaceGlitch(rules));
    } catch (_) {
      return null;
    }
  }

  static (String, String) _place(Uri url) =>
      (url.host, url.pathSegments.length > 1 ? url.pathSegments.first : '');

  Future<RequestPaceGlitch?> _known(Uri url) => (_places[_place(url)] ??= _read(
    url,
  )).timeout(const Duration(seconds: 5), onTimeout: () => null);

  Future<(Uri, Map<String, String>, List<int>?)?> _where(
    Uri url,
    Future<void>? gone,
  ) async {
    if (_sent == null) return null;
    await _known(url);
    if (!_moved.contains(_place(url))) return null;
    final sent = await (_asking[url] ??= _sent(url, gone).whenComplete(() {
      _asking.remove(url);
    }));
    if (sent == null) _moved.remove(_place(url));
    return sent;
  }

  Future<void> wait(Uri url) async {
    final pace = await _known(url);
    final delay = pace?.reserve(_clock.elapsed) ?? Duration.zero;
    if (delay > Duration.zero) await Future<void>.delayed(delay);
  }

  static Future<StreamedResponse> send(
    SourcePaceGlitch? source,
    Uri url,
    Future<StreamedResponse> Function(Uri url, Map<String, String>? own) send, [
    Future<void>? gone,
  ]) async {
    Future<(Uri, Map<String, String>)?> backup() async {
      try {
        return await source?._backup
            ?.call(url)
            .timeout(const Duration(seconds: 5));
      } catch (_) {
        return null;
      }
    }

    final (Uri, Map<String, String>, List<int>?)? sent;
    try {
      sent = await source?._where(url, gone);
    } catch (_) {
      return StreamedResponse(const Stream.empty(), 502);
    }
    if (sent?.$3 case final bytes?) {
      return StreamedResponse(
        Stream.value(bytes),
        200,
        contentLength: bytes.length,
      );
    }
    final StreamedResponse first;
    try {
      first = await send(sent?.$1 ?? url, sent?.$2);
    } catch (_) {
      final next = await backup();
      if (next == null) rethrow;
      return send(next.$1, next.$2);
    }
    if (first.statusCode < 400) return first;
    final next = await backup();
    if (next == null) return first;
    await first.stream.listen(null).cancel();
    return send(next.$1, next.$2);
  }
}
