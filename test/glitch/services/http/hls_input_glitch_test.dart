import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:fake_async/fake_async.dart';
import 'package:mangayomi/glitch/services/http/media_request_glitch.dart';
import 'package:mangayomi/glitch/services/http/sni_fragment_glitch.dart';
import 'package:mangayomi/glitch/services/wireguard/exit_route_glitch.dart';
import 'package:mangayomi/services/http/hls_proxy.dart';

const master =
    '#EXTM3U\n#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="a",NAME="English",URI="audio.m3u8"\n'
    '#EXT-X-STREAM-INF:BANDWIDTH=100,AUDIO="a"\nlow.m3u8\n'
    '#EXT-X-STREAM-INF:BANDWIDTH=200,AUDIO="a"\nhigh.m3u8\n';
const media =
    '#EXTM3U\n#EXT-X-TARGETDURATION:2\n#EXTINF:2,\nsegment.ts\n#EXT-X-ENDLIST\n';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = null;
  setUpAll(
    () => GlitchSniProxy.apply(const SniFragmentConfig(), const SniProxyDns()),
  );
  test('aggregate retained input budget evicts old snapshots', () async {
    final body = '$media#${'x' * (4 * 1024 * 1024 - media.length - 2)}\n';
    final input = HlsInputGlitch('https://budget.example/a.m3u8', [
      {'url': 'https://budget.example/a.m3u8', 'body': body},
      {'url': 'https://budget.example/b.m3u8', 'body': body},
    ], {});
    input.add(Uri.parse('https://budget.example/a.m3u8'), body);
    input.close();
    final urls = <String>[];
    for (var i = 0; i < 9; i++) {
      final entry = 'https://budget.example/$i.m3u8';
      urls.add(
        await HlsProxyService.instance.createPlaylistUrlGlitch(entry, [
          {'url': entry, 'body': body},
        ], {}),
      );
    }
    expect(
      HlsProxyService.instance.releasePlaylistUrlGlitch(urls.first),
      isFalse,
    );
    expect(
      HlsProxyService.instance.releasePlaylistUrlGlitch(urls.last),
      isTrue,
    );
    for (final url in urls) {
      HlsProxyService.instance.releasePlaylistUrlGlitch(url);
    }
  });
  test('registered session expires at its four hour lifetime', () async {
    const entry = 'https://expiry.example/index.m3u8';
    final seed = await HlsProxyService.instance.createPlaylistUrlGlitch(entry, [
      {'url': entry, 'body': media},
    ], {});
    HlsProxyService.instance.releasePlaylistUrlGlitch(seed);
    fakeAsync((clock) {
      String? result;
      HlsProxyService.instance
          .createPlaylistUrlGlitch(entry, [
            {'url': entry, 'body': media},
          ], {})
          .then((url) => result = url);
      clock.flushMicrotasks();
      expect(result, isNotNull);
      clock.elapse(const Duration(hours: 4));
      expect(
        HlsProxyService.instance.releasePlaylistUrlGlitch(result!),
        isFalse,
      );
    });
  });
  test('unused sessions are bounded and can be explicitly released', () async {
    final urls = <String>[];
    for (var i = 0; i < 33; i++) {
      final entry = 'https://a.example/$i/index.m3u8';
      urls.add(
        await HlsProxyService.instance.createPlaylistUrlGlitch(entry, [
          {'url': entry, 'body': media},
        ], {}),
      );
    }
    expect(
      HlsProxyService.instance.releasePlaylistUrlGlitch(urls.first),
      isFalse,
    );
    for (final url in urls.skip(1)) {
      expect(HlsProxyService.instance.releasePlaylistUrlGlitch(url), isTrue);
      expect(HlsProxyService.instance.releasePlaylistUrlGlitch(url), isFalse);
    }
    expect(
      HlsProxyService.instance.releasePlaylistUrlGlitch(
        'http://127.0.0.1:1/x/playlist.m3u8',
      ),
      isFalse,
    );
  });
  test('validates every input and reference before registering', () {
    for (final body in [
      'not hls',
      '#EXTM3U\n#EXTINF:2,\nfile:///private/x\n#EXT-X-ENDLIST\n',
      '#EXTM3U\n#EXT-X-KEY:METHOD=AES-128,URI="http://127.0.0.1/key"\n$media',
      '#EXTM3U\n#EXT-X-KEY:METHOD=AES-128,URI=file:///private/x\n$media',
      '#EXTM3U\n#EXT-X-DEFINE:NAME="x",VALUE="file:///x"\n$media',
      '#EXTM3U\n#EXTINF:2,\nsegment.ts\n',
      '#EXTM3U\n${' ' * (4 * 1024 * 1024)}',
    ]) {
      expect(
        () => HlsInputGlitch('https://a.example/main.m3u8', [
          {'url': 'https://a.example/main.m3u8', 'body': body},
        ], {}),
        throwsFormatException,
      );
    }
    expect(
      () => HlsInputGlitch(
        'https://a.example/main.m3u8',
        [
          {'url': 'https://a.example/main.m3u8', 'body': media},
        ],
        {
          'https://a.example/path': {'Referer': 'synthetic'},
        },
      ),
      throwsFormatException,
    );
  });

  test(
    'audio starts with the master and qualities share only the connection',
    () async {
      final upstream = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => upstream.close(force: true));
      final hits = <(String, String?, String?)>[];
      final peers = <int>{};
      final started = Completer<void>();
      upstream.listen((request) async {
        peers.add(request.connectionInfo!.remotePort);
        hits.add((
          request.uri.path,
          request.headers.value('authorization'),
          request.headers.value('range'),
        ));
        if (!started.isCompleted) started.complete();
        if (hits.last == ('/sound.ts', 'second', null)) {
          request.response.statusCode = HttpStatus.serviceUnavailable;
        } else {
          request.response.write('audio');
        }
        await request.response.close();
      });
      final proxy = HlsProxyService.instance;
      const origin = 'http://cdn.example';
      Future<String> quality(String name) => proxy.createPlaylistUrlGlitch(
        '$origin/$name.m3u8',
        [
          {'url': '$origin/$name.m3u8', 'body': master},
          {
            'url': '$origin/audio.m3u8',
            'body': media.replaceFirst(
              'segment.ts',
              '#EXT-X-KEY:METHOD=AES-128,URI="key"\nsound.ts',
            ),
          },
        ],
        {
          origin: {'Authorization': name},
        },
        client: MediaRequestGlitch(
          lookup: (_) async => [InternetAddress('8.8.8.8')],
          connect: (_, _) =>
              Socket.startConnect(InternetAddress.loopbackIPv4, upstream.port),
        ),
      );
      final a = await quality('first');
      final b = await quality('second');
      final owner = Object();
      proxy.claimPlaybackGlitch([a, b], owner);
      addTearDown(() => proxy.stopPrefetchGlitch(owner));
      final client = HttpClient();
      addTearDown(() => client.close(force: true));
      Future<String> get(String url, [String? range]) async {
        final request = await client.getUrl(Uri.parse(url));
        if (range != null) request.headers.set('range', range);
        return utf8.decoder.bind(await request.close()).join();
      }

      expect(hits, isEmpty);
      for (final url in [a, b]) {
        final top = await get(url);
        await started.future.timeout(const Duration(seconds: 3));
        final audio = RegExp(r'URI="([^"]+)"').firstMatch(top)![1]!;
        final segment = const LineSplitter()
            .convert(await get(audio))
            .singleWhere((l) => l.startsWith('http'));
        expect(await get(segment, 'bytes=0-'), 'audio');
        if (url == a) expect(proxy.releasePlaylistUrlGlitch(a), isTrue);
      }
      expect(peers, hasLength(1));
      expect(hits, [
        ('/sound.ts', 'first', null),
        ('/sound.ts', 'second', null),
        ('/sound.ts', 'second', 'bytes=0-'),
      ]);
    },
  );

  test('serves supplied master, variants and audio; scopes CDN headers; stops all resources', () async {
    final upstream = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => upstream.close(force: true));
    final hits = <String>[];
    upstream.listen((request) async {
      hits.add(request.uri.path);
      expect(request.headers.value('referer'), 'https://reader.example/');
      request.response.headers.set('Content-Type', 'video/mp2t');
      request.response.add([1, 2, 3, 4]);
      await request.response.close();
    });
    final client = MediaRequestGlitch(
      lookup: (_) async => [InternetAddress('8.8.8.8')],
      connect: (_, _) =>
          Socket.startConnect(InternetAddress.loopbackIPv4, upstream.port),
    );
    final root = await HlsProxyService.instance.createPlaylistUrlGlitch(
      'http://cdn.example/master.m3u8',
      [
        {'url': 'http://cdn.example/master.m3u8', 'body': master},
        for (final name in ['low', 'high', 'audio'])
          {'url': 'http://cdn.example/$name.m3u8', 'body': media},
      ],
      {
        'http://cdn.example': {'Referer': 'https://reader.example/'},
      },
      client: client,
    );
    final downstream = HttpClient();
    addTearDown(() => downstream.close(force: true));
    Future<(int, String)> get(String url) async {
      final response = await (await downstream.getUrl(Uri.parse(url))).close();
      return (response.statusCode, await utf8.decoder.bind(response).join());
    }

    final owner = Object();
    HlsProxyService.instance.claimPlaybackGlitch([root], owner);
    final top = await get(root);
    expect(top.$1, 200);
    final variants = const LineSplitter()
        .convert(top.$2)
        .where((line) => line.startsWith('http'))
        .toList();
    final audio = RegExp(r'URI="([^"]+)"').firstMatch(top.$2)![1]!;
    expect(variants.length, 2);
    for (final url in [...variants, audio, variants.first]) {
      final playlist = await get(url);
      expect(playlist.$1, 200);
      final segment = const LineSplitter()
          .convert(playlist.$2)
          .singleWhere((line) => line.startsWith('http'));
      final response = await (await downstream.getUrl(Uri.parse(segment)))
          .close();
      expect(response.statusCode, 200);
      expect(await response.fold<List<int>>([], (a, b) => a..addAll(b)), [
        1,
        2,
        3,
        4,
      ]);
    }
    expect(hits, List.filled(4, '/segment.ts'));
    final forged = Uri.parse(root).replace(
      queryParameters: {
        'url': base64UrlEncode(utf8.encode('http://cdn.example/unlisted')),
      },
    );
    expect((await get(forged.toString())).$1, 404);
    HlsProxyService.instance.stopPrefetchGlitch(owner);
    expect((await get(root)).$1, 404);
    expect((await get(audio)).$1, 404);
  });

  test(
    'rewrites an unregistered child list when the origin honours Range',
    () async {
      final upstream = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => upstream.close(force: true));
      final ranges = <String?>[];
      upstream.listen((request) async {
        final range = request.headers.value('range');
        ranges.add(range);
        if (range != null) {
          request.response.statusCode = 206;
          request.response.headers.set(
            'content-range',
            'bytes 0-${media.length - 1}/${media.length}',
          );
        }
        request.response.add(utf8.encode(media));
        await request.response.close();
      });
      const entry = 'http://lazy.example/master.m3u8';
      final root = await HlsProxyService.instance.createPlaylistUrlGlitch(
        entry,
        [
          {
            'url': entry,
            'body': '#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=100\nlow.m3u8\n',
          },
        ],
        {},
        client: MediaRequestGlitch(
          lookup: (_) async => [InternetAddress('8.8.8.8')],
          connect: (_, _) =>
              Socket.startConnect(InternetAddress.loopbackIPv4, upstream.port),
        ),
      );
      addTearDown(
        () => HlsProxyService.instance.releasePlaylistUrlGlitch(root),
      );
      final downstream = HttpClient();
      addTearDown(() => downstream.close(force: true));
      Future<(int, String)> get(String url, [String? range]) async {
        final request = await downstream.getUrl(Uri.parse(url));
        if (range != null) request.headers.set('range', range);
        final response = await request.close();
        return (response.statusCode, await utf8.decoder.bind(response).join());
      }

      final child = const LineSplitter()
          .convert((await get(root)).$2)
          .singleWhere((line) => line.startsWith('http'));
      addTearDown(() => ExitRouteGlitch.ambient = null);
      ExitRouteGlitch.ambient = 'node:x';
      final answer = await get(child, 'bytes=0-');
      expect(answer.$1, 200);
      expect(answer.$2, contains('http://127.0.0.1:'));
      expect(answer.$2, isNot(contains('\nsegment.ts')));
      final segment = const LineSplitter()
          .convert(answer.$2)
          .singleWhere((line) => line.startsWith('http'));
      expect((await get(segment, 'bytes=2-')).$1, 206);
      expect(ranges, [null, 'bytes=2-']);
    },
  );

  for (final release in [false, true]) {
    test(
      'closes a streaming segment on ${release ? 'release' : 'stop'}',
      () async {
        final gate = Completer<void>();
        final upstream = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() => upstream.close(force: true));
        upstream.listen((request) async {
          request.response.contentLength = 2000000;
          request.response.add(List.filled(200000, 0x47));
          await request.response.flush().catchError((_) {});
          await gate.future;
          await request.response.close().catchError((_) {});
        });
        const entry = 'http://stop.example/index.m3u8';
        final root = await HlsProxyService.instance.createPlaylistUrlGlitch(
          entry,
          [
            {'url': entry, 'body': media},
          ],
          {},
          client: MediaRequestGlitch(
            lookup: (_) async => [InternetAddress('8.8.8.8')],
            connect: (_, _) => Socket.startConnect(
              InternetAddress.loopbackIPv4,
              upstream.port,
            ),
          ),
        );
        final owner = Object();
        HlsProxyService.instance.claimPlaybackGlitch([root], owner);
        final downstream = HttpClient();
        addTearDown(() => downstream.close(force: true));
        final list = await (await downstream.getUrl(Uri.parse(root))).close();
        final segment = const LineSplitter()
            .convert(await utf8.decoder.bind(list).join())
            .singleWhere((line) => line.startsWith('http'));
        final response = await (await downstream.getUrl(Uri.parse(segment)))
            .close();
        final first = Completer<void>();
        final ended = response
            .listen(
              (_) => first.isCompleted ? null : first.complete(),
              onError: (_) {},
            )
            .asFuture<void>()
            .catchError((_) {});
        await first.future;
        if (release) {
          expect(
            HlsProxyService.instance.releasePlaylistUrlGlitch(root),
            isTrue,
          );
        } else {
          HlsProxyService.instance.stopPrefetchGlitch(owner);
        }
        expect(
          HlsProxyService.instance.releasePlaylistUrlGlitch(root),
          isFalse,
        );
        await ended.timeout(const Duration(seconds: 5));
        gate.complete();
        final after = await (await downstream.getUrl(Uri.parse(root))).close();
        await after.drain<void>();
        expect(after.statusCode, 404);
      },
    );
  }

  test(
    'registration fails with a reason when the route cannot be direct',
    () async {
      const entry = 'https://route.example/index.m3u8';
      Future<String> register(Map<String, Object> headers) =>
          HlsProxyService.instance.createPlaylistUrlGlitch(entry, [
            {'url': entry, 'body': media},
          ], headers);
      await expectLater(
        ExitRouteGlitch.run('node:x', () => register({})),
        throwsA(
          isA<FormatException>().having(
            (error) => error.message,
            'message',
            'Unable to register HLS playlists: Media route is not direct',
          ),
        ),
      );
      expect(
        HlsProxyService.instance.releasePlaylistUrlGlitch(await register({})),
        isTrue,
      );
      await expectLater(
        HlsProxyService.instance.createPlaylistUrlGlitch(
          'https://route.example/other.m3u8',
          [
            {'url': entry, 'body': media},
          ],
          {},
        ),
        throwsA(
          isA<FormatException>().having(
            (error) => error.message,
            'message',
            'Unable to register HLS playlists: Missing HLS entry',
          ),
        ),
      );
    },
  );
}
