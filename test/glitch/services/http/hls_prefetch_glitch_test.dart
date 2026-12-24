import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mangayomi/glitch/services/http/hls_prefetch_glitch.dart';
import 'package:mangayomi/services/http/hls_proxy.dart';
import 'package:mangayomi/glitch/modules/anime/utils/playback_network_glitch.dart';

List<Uri> _uris(Iterable<String> names) =>
    names.map((s) => Uri.parse('https://cdn.example/$s')).toList();

Future<List<int>?> _play(
  HlsPrefetchGlitch cache,
  Uri uri, {
  String session = 's',
}) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  final client = HttpClient();
  try {
    server.listen((request) async {
      if (!await cache.serve(
        request,
        session,
        uri,
        path: uri.path,
        headers: {},
        contentTypeForPath: (_) => ContentType.binary,
      )) {
        request.response.statusCode = HttpStatus.notFound;
        await request.response.close();
      }
    });
    final request = await client.getUrl(
      Uri.http('127.0.0.1:${server.port}', uri.path),
    );
    final response = await request.close();
    final bytes = await response.expand((chunk) => chunk).toList();
    return response.statusCode == HttpStatus.ok ? bytes : null;
  } finally {
    client.close(force: true);
    await server.close(force: true);
  }
}

class _CountedUris extends ListBase<Uri> {
  _CountedUris(this.values);
  final List<Uri> values;
  int reads = 0;
  @override
  int get length => values.length;
  @override
  set length(int value) => values.length = value;
  @override
  Uri operator [](int index) {
    reads++;
    return values[index];
  }

  @override
  void operator []=(int index, Uri value) => values[index] = value;
}

void main() {
  test(
    'a full prefetch queue does not rescan a thousand cached segments',
    () async {
      final held = Completer<void>();
      final full = Completer<void>();
      var requests = 0;
      final source = MockClient((request) async {
        requests++;
        if (requests == 1006) full.complete();
        if (int.parse(request.url.pathSegments.last) >= 1000) await held.future;
        return http.Response.bytes([1], 200);
      });
      final segments = _CountedUris(
        List.generate(1006, (i) => Uri.parse('https://cdn.example/$i')),
      );
      final cache = HlsPrefetchGlitch(
        source,
        aheadSeconds: 10000,
        maxAhead: 2000,
      );
      addTearDown(() {
        cache.forgetAll();
        held.complete();
        source.close();
      });
      cache.remember('large', segments, const [], {});
      await full.future.timeout(const Duration(seconds: 10));
      segments.reads = 0;
      expect(
        await _play(
          cache,
          Uri.parse('https://cdn.example/0'),
          session: 'large',
        ),
        [1],
      );
      expect(requests, 1006);
      expect(segments.reads, lessThan(10));
    },
  );
  diskTests();
  for (final (milliseconds, durations, expected) in [
    (0, [2.5, 3.0, 4.0, 2.0], ['a', 'b']),
    (2499, [2.5, 3.0, 4.0, 2.0], ['a', 'b']),
    (2500, [2.5, 3.0, 4.0, 2.0], ['b', 'c']),
    (6000, [2.5, 3.0, 4.0, 2.0], ['c', 'd']),
    (99000, [2.5, 3.0, 4.0, 2.0], ['d']),
    (6000, <double>[], ['a', 'b']),
    (6000, [2.5, 0.0, 4.0, 2.0], ['a', 'b']),
    (6000, [2.5, double.nan, 4.0, 2.0], ['a', 'b']),
  ]) {
    test('resume window at $milliseconds ms with $durations', () async {
      final requested = <String>[];
      final source = MockClient((request) async {
        requested.add(request.url.pathSegments.last);
        return http.Response.bytes([1], 200);
      });
      final cache = HlsPrefetchGlitch(source, aheadSeconds: 1);
      addTearDown(() {
        cache.forget('s');
        source.close();
      });
      cache.remember(
        's',
        _uris(['a', 'b', 'c', 'd']),
        durations,
        {},
        start: Duration(milliseconds: milliseconds),
      );
      for (var i = 0; i < 8; i++) {
        await Future<void>.delayed(Duration.zero);
      }
      expect(requested, expected);
    });
  }

  test('playback URL prefetches the resume window through a master playlist', () async {
    final upstream = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final requested = <String>[];
    final prefetched = Completer<void>();
    upstream.listen((request) async {
      final name = request.uri.pathSegments.last;
      if (name == 'master.m3u8') {
        request.response.write(
          '#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=1000\nmedia.m3u8\n',
        );
      } else if (name == 'media.m3u8') {
        request.response.write(
          '#EXTM3U\n${List.generate(10, (i) => '#EXTINF:6,\n$i.ts\n').join()}#EXT-X-ENDLIST\n',
        );
      } else {
        requested.add(name);
        request.response.add([1, 2]);
        if (requested.length == 2 && !prefetched.isCompleted) {
          prefetched.complete();
        }
      }
      await request.response.close();
    });
    final client = HttpClient();
    addTearDown(() async {
      client.close(force: true);
      await upstream.close(force: true);
    });
    final url = await HlsProxyService.instance.createUrl(
      'http://127.0.0.1:${upstream.port}/master.m3u8',
      {},
    );
    expect(
      await playbackUrlGlitch(
        url,
        {},
        isLocal: false,
        start: const Duration(seconds: 37),
      ),
      url,
    );
    Future<List<Uri>> playlist(String url) async {
      final response = await (await client.getUrl(Uri.parse(url))).close();
      final body = await utf8.decoder.bind(response).join();
      return const LineSplitter()
          .convert(body)
          .where((line) => line.startsWith('http://'))
          .map(Uri.parse)
          .toList();
    }

    final master = await playlist(url);
    await playlist(master.single.toString());
    await prefetched.future.timeout(const Duration(seconds: 5));
    expect(requested, ['6.ts', '7.ts']);
  });

  test('a player that left cannot restart its prefetch', () async {
    final upstream = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final requested = <String>[];
    upstream.listen((request) async {
      final name = request.uri.pathSegments.last;
      if (name.endsWith('.m3u8')) {
        final prefix = name.split('.').first;
        request.response.write(
          '#EXTM3U\n${List.generate(12, (i) => '#EXTINF:6,\n$prefix$i.ts\n').join()}#EXT-X-ENDLIST\n',
        );
      } else {
        requested.add(name);
        request.response.add([1, 2]);
      }
      await request.response.close();
    });
    final client = HttpClient();
    final proxy = HlsProxyService.instance;
    final leaving = Object(), next = Object();
    addTearDown(() async {
      proxy
        ..stopPrefetchGlitch(leaving)
        ..stopPrefetchGlitch(next);
      client.close(force: true);
      await upstream.close(force: true);
    });
    Future<List<int>> read(Uri url) async =>
        (await (await client.getUrl(url)).close()).expand((b) => b).toList();
    Future<List<Uri>> segments(String url) async => const LineSplitter()
        .convert(utf8.decode(await read(Uri.parse(url))))
        .where((line) => line.startsWith('http://'))
        .map(Uri.parse)
        .toList();
    Future<void> settle() =>
        Future<void>.delayed(const Duration(milliseconds: 300));

    final old = await proxy.createUrl(
      'http://127.0.0.1:${upstream.port}/old.m3u8',
      {},
    );
    await playbackUrlGlitch(old, {}, isLocal: false, owner: leaving);
    final list = await segments(old);
    proxy.stopPrefetchGlitch(leaving);
    await settle();
    requested.clear();
    expect(await read(list[1]), [1, 2]);
    await segments(old);
    await settle();
    expect(requested, ['old1.ts']);

    final fresh = await proxy.createUrl(
      'http://127.0.0.1:${upstream.port}/new.m3u8',
      {},
    );
    await playbackUrlGlitch(fresh, {}, isLocal: false, owner: next);
    await segments(fresh);
    proxy.stopPrefetchGlitch(leaving);
    await settle();
    expect(requested, contains('new11.ts'));

    requested.clear();
    await playbackUrlGlitch(old, {}, isLocal: false, owner: next);
    proxy.stopPrefetchGlitch(leaving);
    await segments(old);
    await settle();
    expect(requested, contains('old11.ts'));
  });

  test('prefetch follows the variant the player reads segments from', () async {
    final upstream = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final requested = <String>[];
    final release = Completer<void>();
    final player = Object();
    upstream.listen((request) async {
      final name = request.uri.pathSegments.last;
      if (name == 'master.m3u8') {
        request.response.write(
          '#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=2000\nhi.m3u8\n'
          '#EXT-X-STREAM-INF:BANDWIDTH=1000\nlo.m3u8\n',
        );
      } else if (name.endsWith('.m3u8')) {
        final variant = name.substring(0, 2);
        request.response.write(
          '#EXTM3U\n${List.generate(8, (i) => '#EXTINF:6,\n$variant$i.ts\n').join()}#EXT-X-ENDLIST\n',
        );
      } else {
        requested.add(name);
        await release.future;
        request.response.add([1, 2]);
      }
      await request.response.close();
    });
    final client = HttpClient();
    addTearDown(() async {
      HlsProxyService.instance.stopPrefetchGlitch(player);
      client.close(force: true);
      await upstream.close(force: true);
    });
    final url = await HlsProxyService.instance.createUrl(
      'http://127.0.0.1:${upstream.port}/master.m3u8',
      {},
    );
    Future<List<Uri>> playlist(Uri url) async {
      final response = await (await client.getUrl(url)).close();
      final body = await utf8.decoder.bind(response).join();
      return const LineSplitter()
          .convert(body)
          .where((line) => line.startsWith('http://'))
          .map(Uri.parse)
          .toList();
    }

    final variants = await playlist(Uri.parse(url));
    final hi = await playlist(variants.first);
    final lo = await playlist(variants.last);
    release.complete();
    await (await client.getUrl(hi[1])).close().then((r) => r.drain<void>());
    final deadline = DateTime.now().add(const Duration(seconds: 5));
    while (!requested.contains('hi7.ts') && DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    expect(requested, containsAll(['hi6.ts', 'hi7.ts']));
    final before = requested.length;
    await (await client.getUrl(lo[2])).close().then((r) => r.drain<void>());
    await (await client.getUrl(hi[3])).close().then((r) => r.drain<void>());
    expect(requested.sublist(before), ['lo2.ts']);
  });

  test(
    'reloading a playlist keeps the cursor instead of fetching its beginning',
    () async {
      final requested = <Uri>[];
      final source = MockClient((request) async {
        requested.add(request.url);
        return http.Response.bytes([1], 200);
      });
      final cache = HlsPrefetchGlitch(source, aheadSeconds: 2);
      final urls = _uris(List.generate(20, (i) => 's$i'));
      addTearDown(() {
        cache.forget('s');
        source.close();
      });
      cache.remember('s', urls, List.filled(20, 1.0), {});
      for (var i = 0; i < 8; i++) {
        await Future<void>.delayed(Duration.zero);
      }
      await _play(cache, urls[10]);
      for (var i = 0; i < 8; i++) {
        await Future<void>.delayed(Duration.zero);
      }
      requested.clear();
      cache.remember('s', List.of(urls), List.filled(20, 1.0), {});
      for (var i = 0; i < 8; i++) {
        await Future<void>.delayed(Duration.zero);
      }
      expect(requested, isEmpty);
      expect(await _play(cache, urls[11]), [1]);
      expect(requested, isNot(contains(urls[11])));
    },
  );

  test(
    'a short backward seek releases cached segments outside the new window',
    () async {
      final requested = <Uri>[];
      final source = MockClient((request) async {
        requested.add(request.url);
        return http.Response.bytes([1], 200);
      });
      final cache = HlsPrefetchGlitch(source, aheadSeconds: 4);
      final urls = _uris(List.generate(20, (i) => 's$i'));
      addTearDown(() {
        cache.forget('s');
        source.close();
      });
      cache.remember('s', urls, List.filled(20, 1.0), {});
      await _play(cache, urls[6]);
      for (var i = 0; i < 8; i++) {
        await Future<void>.delayed(Duration.zero);
      }
      await _play(cache, urls[5]);
      expect(requested.where((u) => u == urls[10]), hasLength(1));
      expect(await _play(cache, urls[8]), [1]);
      expect(requested.where((u) => u == urls[8]), hasLength(1));
      expect(requested.where((u) => u == urls[10]), hasLength(2));
    },
  );

  test(
    'window follows the playback cursor within the time budget and concurrency',
    () async {
      var active = 0, maxActive = 0;
      final requested = <String>[];
      final gate = Completer<void>();
      final client = MockClient((request) async {
        requested.add(request.url.pathSegments.last);
        active++;
        if (active > maxActive) maxActive = active;
        expect(request.headers['referer'], 'https://source.example/');
        expect(request.headers.containsKey('range'), false);
        await gate.future;
        active--;
        return http.Response.bytes(List.filled(4, 1), 200);
      });
      final cache = HlsPrefetchGlitch(client, aheadSeconds: 6, concurrency: 3);
      final segments = _uris(['a', 'b', 'c', 'd', 'e', 'f', 'g', 'h', 'i']);
      cache.remember('s', segments, List.filled(9, 2), {
        'referer': 'https://source.example/',
        'range': 'bytes=0-',
      });
      await Future<void>.delayed(Duration.zero);
      expect(requested, ['a', 'b', 'c']);
      expect(maxActive, 3);
      gate.complete();
      await Future<void>.delayed(Duration.zero);
      await _play(cache, segments[1]);
      await Future<void>.delayed(Duration.zero);
      expect(requested, ['a', 'b', 'c', 'd', 'e']);

      expect(await _play(cache, segments[2]), List.filled(4, 1));
      expect(await _play(cache, segments[3], session: 'other'), isNull);
      expect(await _play(cache, segments[0]), List.filled(4, 1));
      expect(requested.where((s) => s == 'a'), hasLength(2));
    },
  );

  test('a seek abandons pending fetches outside the new window', () async {
    final started = <String>[];
    final aborted = <String>[];
    final client = MockClient.streaming((request, body) async {
      final name = request.url.pathSegments.last;
      started.add(name);
      if (name == 's20') return http.StreamedResponse(Stream.value([1]), 200);
      final controller = StreamController<List<int>>();
      (request as http.AbortableRequest).abortTrigger?.then((_) {
        aborted.add(name);
        controller.close();
      });
      controller.add([1]);
      return http.StreamedResponse(controller.stream, 200);
    });
    final cache = HlsPrefetchGlitch(client, aheadSeconds: 2, concurrency: 2);
    final names = List.generate(30, (i) => 's$i');
    final segments = _uris(names);
    cache.remember('s', segments, const [], {});
    await Future<void>.delayed(Duration.zero);
    expect(started, ['s0', 's1']);
    await _play(cache, segments[20]);
    await Future<void>.delayed(Duration.zero);
    expect(aborted, ['s0', 's1']);
    expect(started.sublist(2), ['s20', 's21', 's22']);
    cache.forgetAll();
  });

  test(
    'byte budget stops new fetches instead of growing without bound',
    () async {
      final requested = <Uri>[];
      final client = MockClient((request) async {
        requested.add(request.url);
        return http.Response.bytes(List.filled(8, 1), 200);
      });
      final cache = HlsPrefetchGlitch(
        client,
        maxBytes: 12,
        aheadSeconds: 10,
        concurrency: 1,
      );
      final segments = _uris(['a', 'b', 'c', 'd']);
      cache.remember('s', segments, const [], {});
      for (var i = 0; i < 6; i++) {
        await Future<void>.delayed(Duration.zero);
      }
      expect(requested, segments.take(2));
      expect(await _play(cache, segments[0]), hasLength(8));
      expect(await _play(cache, segments[1]), hasLength(8));
      await Future<void>.delayed(Duration.zero);
      expect(await _play(cache, segments[2]), hasLength(8));
      expect(requested, segments);
    },
  );

  test(
    'failed, truncated and oversized responses cannot become cached media',
    () async {
      for (final status in [403, 200]) {
        final requested = <Uri>[];
        final cache = HlsPrefetchGlitch(
          MockClient.streaming((request, body) async {
            final retry = requested.contains(request.url);
            requested.add(request.url);
            if (retry) return http.StreamedResponse(Stream.value([1]), 200);
            return http.StreamedResponse(
              Stream.value(utf8.encode('bad')),
              status,
              contentLength: 99,
            );
          }),
        );
        final urls = _uris(['1', '2']);
        cache.remember('s', urls, const [], {});
        expect(await _play(cache, urls[0]), [1]);
        expect(await _play(cache, urls[1]), [1]);
        expect(requested, [...urls, ...urls]);
      }
    },
  );

  test('rejected response streams are cancelled', () async {
    for (final status in [403, 200]) {
      final cancelled = Completer<void>();
      final controller = StreamController<List<int>>(
        onCancel: () => cancelled.complete(),
      );
      final cache = HlsPrefetchGlitch(
        MockClient.streaming(
          (request, body) async => http.StreamedResponse(
            controller.stream,
            status,
            contentLength: 100,
          ),
        ),
        maxSegmentBytes: 10,
      );
      final urls = _uris(['rejected']);
      cache.remember('s', urls, const [], {});

      await cancelled.future.timeout(const Duration(seconds: 2));
      await controller.close();
    }
  });

  test('failed buffered bytes do not starve the next prefetch', () async {
    final requested = <Uri>[];
    final urls = _uris(['truncated', 'next']);
    final cache = HlsPrefetchGlitch(
      MockClient.streaming((request, body) async {
        requested.add(request.url);
        return http.StreamedResponse(
          Stream.value(List.filled(8, 1)),
          200,
          contentLength: request.url == urls.first ? 9 : 8,
        );
      }),
      maxBytes: 8,
      concurrency: 1,
    );
    cache.remember('s', urls, const [], {});
    for (var i = 0; i < 6; i++) {
      await Future<void>.delayed(Duration.zero);
    }
    expect(requested, urls);
    expect(await _play(cache, urls.last), hasLength(8));
    expect(requested, urls);
    cache.forget('s');
  });

  test('a seek releases completed segments outside the new window', () async {
    final urls = _uris(List.generate(30, (i) => 's$i'));
    final requested = <Uri>[];
    final cache = HlsPrefetchGlitch(
      MockClient((request) async {
        requested.add(request.url);
        return http.Response.bytes([1, 2], 200);
      }),
      aheadSeconds: 4,
    );
    cache.remember('s', urls, const [], {});
    for (var i = 0; i < 6; i++) {
      await Future<void>.delayed(Duration.zero);
    }
    await _play(cache, urls[20]);
    for (var i = 0; i < 6; i++) {
      await Future<void>.delayed(Duration.zero);
    }
    await _play(cache, urls[0]);
    expect(await _play(cache, urls[1]), [1, 2]);
    expect(requested.where((u) => u == urls[21]), hasLength(1));
    expect(await _play(cache, urls[21]), [1, 2]);
    expect(requested.where((u) => u == urls[21]), hasLength(2));
    cache.forget('s');
  });

  test('only complete non-byte-range VOD playlists are prefetched', () {
    final base = Uri.parse('https://cdn.example/path/index.m3u8');
    const media = '#EXTM3U\n#EXTINF:4,\n1.ts\n#EXTINF:2.5,\n2.ts\n';
    expect(HlsPrefetchGlitch.playlist(media, base).segments, isEmpty);
    expect(
      HlsPrefetchGlitch.playlist(
        '$media#EXT-X-BYTERANGE:12\n#EXT-X-ENDLIST',
        base,
      ).segments,
      isEmpty,
    );
    final parsed = HlsPrefetchGlitch.playlist('$media#EXT-X-ENDLIST', base);
    expect(parsed.segments.map((u) => u.path), ['/path/1.ts', '/path/2.ts']);
    expect(parsed.durations, [4, 2.5]);
  });

  test('segments stream through the proxy while still downloading and keep '
      'seek ranges and source headers intact', () async {
    final upstream = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => upstream.close(force: true));
    final release = Completer<void>();
    upstream.listen((request) async {
      request.response.bufferOutput = false;
      expect(request.headers.value('referer'), 'https://source.example/');
      if (request.uri.path.endsWith('.m3u8')) {
        request.response.write(
          '#EXTM3U\n#EXTINF:4,\na.ts\n#EXTINF:4,\nb.ts\n#EXT-X-ENDLIST\n',
        );
      } else if (request.headers.value('range') == 'bytes=2-3') {
        request.response.statusCode = 206;
        request.response.headers.set('Content-Range', 'bytes 2-3/4');
        request.response.add([3, 4]);
      } else {
        expect(request.headers.value('range'), isNull);
        request.response.contentLength = 4;
        request.response.add([1, 2]);
        await request.response.flush();
        if (request.uri.path.endsWith('a.ts')) await release.future;
        request.response.add([3, 4]);
      }
      await request.response.close();
    });
    final client = HttpClient();
    addTearDown(() => client.close(force: true));
    final proxy = await HlsProxyService.instance.createUrl(
      'http://127.0.0.1:${upstream.port}/index.m3u8',
      {'Referer': 'https://source.example/'},
    );
    final urls = (await _readText(client, proxy))
        .split('\n')
        .where((s) => s.startsWith('http://'))
        .map(Uri.parse)
        .toList();
    final first = await client.getUrl(urls.first);
    first.headers.set('Range', 'bytes=0-');
    final response = await first.close();
    final chunks = <List<int>>[];
    final done = response.forEach(chunks.add);
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(chunks.expand((c) => c).toList(), [1, 2]);
    release.complete();
    await done;
    expect(chunks.expand((c) => c).toList(), [1, 2, 3, 4]);
    final seek = await client.getUrl(urls.last);
    seek.headers.set('Range', 'bytes=2-3');
    final partial = await seek.close();
    expect(partial.statusCode, 206);
    expect(partial.headers.value('content-range'), 'bytes 2-3/4');
    expect(await partial.expand((b) => b).toList(), [3, 4]);
  });
  test('active playback delays new speculative requests until its transfer finishes', () async {
    final currentGate = Completer<void>(), aheadGate = Completer<void>();
    final aheadDone = Completer<void>();
    final urls = _uris(['current', 'ahead', 'later']);
    final requested = <Uri>[];
    Stream<List<int>> chunks(Uri uri) async* {
      yield [1];
      if (uri == urls[0]) await currentGate.future;
      if (uri == urls[1]) await aheadGate.future;
      yield [2];
      if (uri == urls[1]) aheadDone.complete();
    }

    final source = MockClient.streaming((request, _) async {
      requested.add(request.url);
      return http.StreamedResponse(chunks(request.url), 200);
    });
    final cache = HlsPrefetchGlitch(source, concurrency: 2);
    cache.remember('s', urls, [4, 4, 4], {});
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      await cache.serve(
        request,
        's',
        urls.first,
        path: 'current.ts',
        headers: {},
        contentTypeForPath: (_) => ContentType.binary,
      );
    });
    final client = HttpClient();
    addTearDown(() async {
      if (!currentGate.isCompleted) currentGate.complete();
      if (!aheadGate.isCompleted) aheadGate.complete();
      cache.forget('s');
      client.close(force: true);
      source.close();
      await server.close(force: true);
    });
    final response = await (await client.getUrl(
      Uri.parse('http://127.0.0.1:${server.port}/current.ts'),
    )).close();
    final firstChunk = Completer<void>();
    final done = response.forEach((_) {
      if (!firstChunk.isCompleted) firstChunk.complete();
    });
    await firstChunk.future;
    aheadGate.complete();
    await aheadDone.future;
    for (var i = 0; i < 8; i++) {
      await Future<void>.delayed(Duration.zero);
    }
    expect(requested, urls.take(2).toList());
    currentGate.complete();
    await done;
    for (var i = 0; i < 8; i++) {
      await Future<void>.delayed(Duration.zero);
    }
    expect(requested, urls);
  });

  for (final knownLength in [false, true]) {
    test(
      'active segments exceed the cache limit without truncation, known length=$knownLength',
      () async {
        final release = Completer<void>();
        Stream<List<int>> chunks() async* {
          yield [1, 2, 3, 4];
          await release.future;
          yield [5, 6, 7, 8, 9];
        }

        var transfers = 0;
        final source = MockClient.streaming((request, _) async {
          transfers++;
          return http.StreamedResponse(
            chunks(),
            200,
            contentLength: knownLength ? 9 : null,
          );
        });
        final cache = HlsPrefetchGlitch(source, maxSegmentBytes: 8);
        final uri = _uris(['large.ts']).single;
        cache.remember('s', [uri], [10], {});
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        final handled = <bool>[];
        server.listen((request) async {
          final result = await cache.serve(
            request,
            's',
            uri,
            path: 'large.ts',
            headers: {},
            contentTypeForPath: (_) => ContentType.binary,
          );
          handled.add(result);
          if (!result) {
            request.response.add(List.generate(9, (i) => i + 1));
            await request.response.close();
          }
        });
        final client = HttpClient();
        addTearDown(() async {
          if (!release.isCompleted) release.complete();
          cache.forget('s');
          client.close(force: true);
          source.close();
          await server.close(force: true);
        });
        final local = Uri.parse('http://127.0.0.1:${server.port}/large.ts');
        final response = await (await client.getUrl(local)).close();
        final firstChunk = Completer<void>();
        final bytes = <int>[];
        final done = response.forEach((chunk) {
          bytes.addAll(chunk);
          if (!firstChunk.isCompleted) firstChunk.complete();
        });
        await firstChunk.future.timeout(const Duration(seconds: 5));
        expect(bytes, [1, 2, 3, 4]);
        final duplicate = await (await client.getUrl(local)).close();
        expect(
          await duplicate.expand((chunk) => chunk).toList(),
          List.generate(9, (i) => i + 1),
        );
        expect(handled, [false]);
        release.complete();
        await done;
        expect(bytes, List.generate(9, (i) => i + 1));
        expect(handled, [false, true]);
        final before = transfers;
        expect(await _play(cache, uri), List.generate(9, (i) => i + 1));
        expect(transfers, before + 1);
      },
    );
  }

  test('a segment being streamed is not cut when the player already asks for the next one', () async {
    final upstream = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => upstream.close(force: true));
    final release = Completer<void>();
    upstream.listen((request) async {
      request.response.bufferOutput = false;
      if (request.uri.path.endsWith('.m3u8')) {
        request.response.write(
          '#EXTM3U\n#EXTINF:1,\na.ts\n#EXTINF:1,\nb.ts\n#EXTINF:1,\nc.ts\n#EXT-X-ENDLIST\n',
        );
      } else {
        request.response.contentLength = 4;
        request.response.add([1, 2]);
        await request.response.flush();
        if (request.uri.path.endsWith('a.ts')) await release.future;
        request.response.add([3, 4]);
      }
      await request.response.close();
    });
    final client = HttpClient();
    addTearDown(() => client.close(force: true));
    final proxy = await HlsProxyService.instance.createUrl(
      'http://127.0.0.1:${upstream.port}/index.m3u8',
      {},
    );
    final urls = (await _readText(client, proxy))
        .split('\n')
        .where((s) => s.startsWith('http://'))
        .map(Uri.parse)
        .toList();
    final first = await (await client.getUrl(urls[0])).close();
    final firstBytes = first.expand((b) => b).toList();
    await Future<void>.delayed(const Duration(milliseconds: 100));
    final second = await (await client.getUrl(urls[1])).close();
    expect(await second.expand((b) => b).toList(), [1, 2, 3, 4]);
    release.complete();
    expect(await firstBytes, [1, 2, 3, 4]);
    final third = await (await client.getUrl(urls[2])).close();
    expect(await third.expand((b) => b).toList(), [1, 2, 3, 4]);
  });
}

Future<String> _readText(HttpClient client, String url) async {
  final request = await client.getUrl(Uri.parse(url));
  final response = await request.close();
  expect(response.statusCode, HttpStatus.ok);
  return utf8.decoder.bind(response).join();
}

Future<void> _settle(bool Function() done) async {
  final deadline = DateTime.now().add(const Duration(seconds: 10));
  while (!done() && DateTime.now().isBefore(deadline)) {
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
  expect(done(), isTrue);
}

void diskTests() {
  late Directory store;
  setUp(() => store = Directory.systemTemp.createTempSync('hls_disk_test'));
  tearDown(() {
    if (store.existsSync()) store.deleteSync(recursive: true);
  });

  test('disk mode fetches the whole playlist once and keeps what was played '
      'for a seek back', () async {
    final requested = <String>[];
    final cache = HlsPrefetchGlitch(
      MockClient((request) async {
        requested.add(request.url.pathSegments.last);
        return http.Response.bytes([1, 2, 3], 200);
      }),
      aheadSeconds: 2,
      concurrency: 2,
      store: store,
    );
    final urls = _uris(List.generate(40, (i) => 's$i'));
    cache.remember('s', urls, List.filled(40, 1.0), {});
    await _settle(
      () =>
          requested.length == 40 &&
          store.listSync(recursive: true).whereType<File>().length == 40,
    );
    await _play(cache, urls[30]);
    await _play(cache, urls[5]);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(requested.length, 40);
    expect(await _play(cache, urls[6]), [1, 2, 3]);
    expect(await _play(cache, urls[6]), [1, 2, 3]);
    expect(await _play(cache, urls[39]), [1, 2, 3]);
    expect(requested.length, 40);
    cache.forgetAll();
    await _settle(() => store.listSync().isEmpty);
  });

  test('disk mode keeps distant fetches during steady playback and '
      'restarts from a seek target', () async {
    final started = <String>[];
    final aborted = <String>[];
    final gates = <String, StreamController<List<int>>>{};
    final cache = HlsPrefetchGlitch(
      MockClient.streaming((request, body) async {
        final name = request.url.pathSegments.last;
        started.add(name);
        if (name == 's40') return http.StreamedResponse(Stream.value([1]), 200);
        final controller = gates[name] = StreamController<List<int>>();
        (request as http.AbortableRequest).abortTrigger?.then((_) {
          aborted.add(name);
          controller.close();
        });
        controller.add([1]);
        return http.StreamedResponse(controller.stream, 200);
      }),
      aheadSeconds: 2,
      concurrency: 2,
      store: store,
    );
    final urls = _uris(List.generate(60, (i) => 's$i'));
    cache.remember('s', urls, const [], {});
    await Future<void>.delayed(Duration.zero);
    await _settle(() => started.length == 2);
    for (final name in ['s0', 's1']) {
      await gates[name]!.close();
    }
    await _settle(() => started.length == 4);
    for (final name in ['s2', 's3']) {
      await gates[name]!.close();
    }
    await _settle(() => started.contains('s5'));
    await _play(cache, urls[0]);
    await _play(cache, urls[1]);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(aborted, isNot(anyOf(contains('s4'), contains('s5'))));
    await _play(cache, urls[40]);
    await _settle(() => started.contains('s42'));
    expect(aborted, containsAll(['s4', 's5']));
    expect(started.sublist(started.length - 2), ['s41', 's42']);
    cache.forgetAll();
  });

  test(
    'disk mode drops played segments first when the budget is full',
    () async {
      final cache = HlsPrefetchGlitch(
        MockClient((_) async => http.Response.bytes(List.filled(10, 7), 200)),
        concurrency: 1,
        store: store,
        diskBytes: 60,
      );
      final urls = _uris(List.generate(20, (i) => 's$i'));
      cache.remember('s', urls, const [], {});
      Directory dir() => store.listSync().whereType<Directory>().single;
      await _settle(
        () => store.listSync().isNotEmpty && dir().listSync().length == 6,
      );
      await _play(cache, urls[4]);
      await _settle(() => File('${dir().path}/9').existsSync());
      expect(File('${dir().path}/3').existsSync(), isFalse);
      expect(File('${dir().path}/4').existsSync(), isTrue);
      expect(await _play(cache, urls[5]), List.filled(10, 7));
      cache.forgetAll();
    },
  );
}
