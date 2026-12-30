import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/services/http/hls_proxy.dart';

void main() {
  test('playlist and key are fetched once before the player asks', () async {
    final hits = <String, int>{};
    final upstream = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => upstream.close(force: true));
    upstream.listen((request) async {
      hits.update(request.uri.path, (n) => n + 1, ifAbsent: () => 1);
      if (request.uri.path.endsWith('.m3u8')) {
        request.response.write(
          '#EXTM3U\n#EXT-X-KEY:METHOD=AES-128,URI="key.bin"\n'
          '#EXTINF:4,\nseg0.ts\n#EXTINF:4,\nseg1.ts\n#EXT-X-ENDLIST\n',
        );
      } else if (request.uri.path.endsWith('key.bin')) {
        request.response.add(List<int>.generate(16, (i) => i));
      } else {
        request.response.add(List<int>.filled(8, 7));
      }
      await request.response.close();
    });
    final local = await HlsProxyService.instance.createUrl(
      'http://127.0.0.1:${upstream.port}/media.m3u8',
      {},
    );
    for (var i = 0; i < 40 && hits['/key.bin'] != 1; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    expect(hits['/media.m3u8'], 1);
    expect(hits['/key.bin'], 1);

    final client = HttpClient();
    addTearDown(() => client.close(force: true));
    Future<HttpClientResponse> get(String url) async =>
        (await client.getUrl(Uri.parse(url))).close();
    final playlist = await utf8.decoder.bind(await get(local)).join();
    expect(hits['/media.m3u8'], 1);
    final keyUrl = RegExp(r'URI="([^"]+)"').firstMatch(playlist)!.group(1)!;
    final key = await (await get(keyUrl))
        .fold<List<int>>([], (a, b) => a..addAll(b));
    expect(key, List<int>.generate(16, (i) => i));
    expect(hits['/key.bin'], 1);

    expect(await utf8.decoder.bind(await get(local)).join(), playlist);
    expect(hits['/media.m3u8'], 1);
  });

  const master = '#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=1\nmedia.m3u8\n';
  const vod = '#EXTM3U\n#EXTINF:4,\nseg0.ts\n#EXT-X-ENDLIST\n';
  const live = '#EXTM3U\n#EXTINF:4,\nseg0.ts\n';

  Future<
    ({
      Map<String, int> hits,
      String local,
      Future<(int, String)> Function(String) get,
    })
  >
  open(String entry, String Function(String path, int hit) body) async {
    final hits = <String, int>{};
    final upstream = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => upstream.close(force: true));
    upstream.listen((request) async {
      final path = request.uri.path;
      final text = body(
        path,
        hits.update(path, (n) => n + 1, ifAbsent: () => 1),
      );
      if (text.isEmpty) request.response.statusCode = HttpStatus.forbidden;
      request.response.write(text);
      await request.response.close();
    });
    final client = HttpClient();
    addTearDown(() => client.close(force: true));
    return (
      hits: hits,
      local: await HlsProxyService.instance.createUrl(
        'http://127.0.0.1:${upstream.port}$entry',
        {},
      ),
      get: (String url) async {
        final response = await (await client.getUrl(Uri.parse(url))).close();
        return (response.statusCode, await utf8.decoder.bind(response).join());
      },
    );
  }

  test('single-use master and VOD playlists are replayed', () async {
    final s = await open(
      '/master.m3u8',
      (path, hit) => hit > 1 ? '' : (path == '/master.m3u8' ? master : vod),
    );
    final first = await s.get(s.local);
    final mediaUrl = first.$2.trim().split('\n').last;
    final media = await s.get(mediaUrl);
    expect(media.$2, contains('#EXT-X-ENDLIST'));
    expect(await s.get(s.local), first);
    expect(await s.get(mediaUrl), media);
    expect(s.hits['/master.m3u8'], 1);
    expect(s.hits['/media.m3u8'], 1);
  });

  test('live playlists are fetched every time', () async {
    final s = await open('/live.m3u8', (path, hit) => '$live#hit$hit\n');
    expect((await s.get(s.local)).$2, contains('#hit1'));
    expect((await s.get(s.local)).$2, contains('#hit2'));
  });

  test('reopening the proxy URL asks upstream again', () async {
    final s = await open('/media.m3u8', (path, hit) => '$vod#hit$hit\n');
    expect((await s.get(s.local)).$2, contains('#hit1'));
    HlsProxyService.instance.setPlaybackStartGlitch(
      Uri.parse(s.local),
      Duration.zero,
    );
    expect((await s.get(s.local)).$2, contains('#hit2'));
    expect((await s.get(s.local)).$2, contains('#hit2'));
    expect(s.hits['/media.m3u8'], 2);
  });

  test('reopening keeps the first playlists when upstream refuses', () async {
    final s = await open(
      '/master.m3u8',
      (path, hit) => hit > 1 ? '' : (path == '/master.m3u8' ? master : vod),
    );
    final first = await s.get(s.local);
    final mediaUrl = first.$2.trim().split('\n').last;
    final media = await s.get(mediaUrl);
    HlsProxyService.instance.setPlaybackStartGlitch(
      Uri.parse(s.local),
      Duration.zero,
    );
    expect(await s.get(s.local), first);
    expect(await s.get(mediaUrl), media);
    expect(s.hits['/media.m3u8'], 1);
  });

  test('a session keeps at most 16 playlists', () async {
    final s = await open(
      '/master.m3u8',
      (path, hit) => path == '/master.m3u8'
          ? '#EXTM3U\n${List.generate(17, (i) => "#EXT-X-STREAM-INF:BANDWIDTH=1\n$i.m3u8").join("\n")}\n'
          : '$vod#hit$hit\n',
    );
    final master = await s.get(s.local);
    final siblings = LineSplitter.split(master.$2)
        .where((s) => s.startsWith('http'))
        .toList();
    for (var i = 0; i <= 16; i++) {
      await s.get(siblings[i]);
    }
    expect((await s.get(siblings[16])).$2, contains('#hit1'));
    expect((await s.get(siblings[0])).$2, contains('#hit2'));
  });
}
