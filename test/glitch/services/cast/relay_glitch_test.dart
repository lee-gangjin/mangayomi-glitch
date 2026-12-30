import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mangayomi/glitch/services/cast/relay_glitch.dart';

void main() {
  test('relay selects a local subnet address, never the remote TV address', () {
    final tv = InternetAddress('192.168.10.55');
    final selected = castSubnetAddressGlitch(tv, [
      (InternetAddress('172.20.0.1'), 16),
      (InternetAddress('100.100.1.1'), 32),
      (InternetAddress('192.168.20.1'), 16),
      (InternetAddress('192.168.10.8'), 24),
    ]);
    expect(selected?.address, '192.168.10.8');
    expect(selected?.address, isNot(tv.address));
    expect(
      castSubnetAddressGlitch(InternetAddress('10.1.3.4'), [
        (InternetAddress('10.1.2.5'), 23),
        (InternetAddress('10.1.4.5'), 23),
      ])?.address,
      '10.1.2.5',
    );
    expect(
      castSubnetAddressGlitch(InternetAddress('fd00:1::55'), [
        (InternetAddress('fd00:2::8'), 64),
        (InternetAddress('fd00:1::8'), 64),
      ])?.address,
      'fd00:1::8',
    );
    expect(
      castSubnetAddressGlitch(tv, [
        (InternetAddress.anyIPv4, 0),
        (InternetAddress('192.168.10.8'), 33),
        (InternetAddress('10.0.0.1'), 8),
      ]),
      null,
    );
  });

  test(
    'file relay restricts paths, methods and ranges and closes permanently',
    () async {
      final directory = await Directory.systemTemp.createTemp('cast-test-');
      final file = await File('${directory.path}/page.jpg')
          .writeAsBytes([0, 1, 2, 3, 4]);
      final upstream = MockClient((_) async => http.Response('', 500));
      final relay = CastRelayGlitch(upstream);
      final client = http.Client();
      addTearDown(() async {
        client.close();
        upstream.close();
        await relay.close();
        await directory.delete(recursive: true);
      });
      await relay.start(address: InternetAddress.loopbackIPv4);
      final movie = await file.copy('${directory.path}/E.1.mkv');
      final head = await client.head(relay.file(() async => movie));
      expect(head.headers['content-type'], 'video/x-matroska');
      final url = relay.file(() async => file);
      final response = await client.get(url, headers: {'Range': 'bytes=1-3'});
      expect(response.statusCode, 206);
      expect(response.bodyBytes, [1, 2, 3]);
      expect(response.headers['content-range'], 'bytes 1-3/5');
      expect((await client.head(url)).headers['content-length'], '5');
      expect((await client.get(url.replace(path: '/wrong/0'))).statusCode, 404);
      expect((await client.post(url)).statusCode, 405);
      expect(
        (await client.get(url, headers: {'Range': 'bytes=5-'})).statusCode,
        416,
      );
      final options = await client.send(http.Request('OPTIONS', url));
      expect(options.statusCode, 204);
      expect(options.headers['access-control-allow-private-network'], 'true');
      await options.stream.drain<void>();
      await relay.close();
      await expectLater(
        relay.start(address: InternetAddress.loopbackIPv4),
        throwsStateError,
      );
    },
  );

  test(
    'range parser handles suffixes, empty files and overflowing numbers',
    () {
      expect(castByteRangeGlitch(null, 0), (0, 0));
      expect(castByteRangeGlitch('bytes=-2', 5), (3, 5));
      expect(castByteRangeGlitch('bytes=2-', 5), (2, 5));
      expect(castByteRangeGlitch('bytes=0-9223372036854775807', 5), (0, 5));
      for (final value in [
        'bytes=-0',
        'bytes=3-2',
        'bytes=0-1,3-4',
        'bytes=999999999999999999999999-3',
        'bytes=0-999999999999999999999999',
      ]) {
        expect(castByteRangeGlitch(value, 5), isNull, reason: value);
      }
    },
  );

  test(
    'HLS relay resolves redirects and strips credentials across origins',
    () async {
      final requests = <http.Request>[];
      final upstream = MockClient((request) async {
        requests.add(request);
        if (request.url.host == 'origin.test') {
          return http.Response(
            '',
            302,
            headers: {'location': 'https://cdn.test/dir/main.m3u8'},
          );
        }
        if (request.url.path.endsWith('.m3u8')) {
          return http.Response(
            '#EXTM3U\n#EXT-X-KEY:METHOD=AES-128,URI="key.bin"\nsegment.ts\n',
            200,
            headers: {'content-type': 'application/vnd.apple.mpegurl'},
          );
        }
        return http.Response.bytes(
          [1, 2],
          206,
          headers: {'content-range': 'bytes 0-1/5'},
        );
      });
      final relay = CastRelayGlitch(upstream);
      final client = http.Client();
      addTearDown(() async {
        client.close();
        upstream.close();
        await relay.close();
      });
      await relay.start(address: InternetAddress.loopbackIPv4);
      final uri = relay.remote(Uri.parse('https://origin.test/list'), {
        'Authorization': 'test-token',
        'Cookie': 'test-cookie',
        'Referer': 'https://origin.test/',
      });
      final playlist = await client.get(uri);
      expect(playlist.statusCode, 200);
      final lines = playlist.body.split('\n');
      expect(lines[1], contains(relay.base.toString()));
      final segment = await client.get(
        Uri.parse(lines[2]),
        headers: {'Range': 'bytes=0-1'},
      );
      expect(segment.statusCode, 206);
      expect(segment.headers['content-range'], 'bytes 0-1/5');
      expect(requests.last.url.toString(), 'https://cdn.test/dir/segment.ts');
      expect(requests.first.headers['Authorization'], 'test-token');
      for (final request in requests.skip(1)) {
        expect(
          request.headers.keys.map((key) => key.toLowerCase()),
          isNot(contains('authorization')),
        );
        expect(
          request.headers.keys.map((key) => key.toLowerCase()),
          isNot(contains('cookie')),
        );
      }
      expect(requests.last.headers['Range'], 'bytes=0-1');
    },
  );

  test(
    'extensionless playlists split across network chunks are detected',
    () async {
      final upstream = MockClient.streaming(
        (request, _) async => http.StreamedResponse(
          Stream.fromIterable(
            ['#EX', 'TM3', 'U\n', 'clip.ts\n'].map(utf8.encode),
          ),
          200,
          headers: {'content-type': 'application/octet-stream'},
        ),
      );
      final relay = CastRelayGlitch(upstream);
      final client = http.Client();
      addTearDown(() async {
        client.close();
        upstream.close();
        await relay.close();
      });
      final source = Uri.parse('https://origin.test/playlist');
      expect(
        await relay.videoType(source, {}),
        'application/vnd.apple.mpegurl',
      );
      await relay.start(address: InternetAddress.loopbackIPv4);
      final result = await client.get(relay.remote(source, {}));
      expect(result.body, startsWith('#EXTM3U\n${relay.base}'));
      expect(result.headers['content-type'], contains('mpegurl'));
    },
  );

  test(
    'HLS segments served as JPEG retain bytes but use MPEG-TS MIME',
    () async {
      final segment = List<int>.generate(
        188 * 4,
        (i) => switch (i % 188) {
          0 => 0x47,
          1 => 0x40,
          2 => 0x11,
          3 => 0x10,
          _ => 0xff,
        },
      );
      final upstream = MockClient.streaming((request, _) async {
        if (request.url.path.endsWith('.m3u8')) {
          return http.StreamedResponse(
            Stream.value(utf8.encode('#EXTM3U\n#EXTINF:5,\nclip.jpg\n')),
            200,
            headers: {'content-type': 'application/vnd.apple.mpegurl'},
          );
        }
        final bytes = request.url.path.endsWith('image.jpg')
            ? [0xff, 0xd8, 0xff, ...segment]
            : segment;
        return http.StreamedResponse(
          Stream.fromIterable([
            for (var i = 0; i < bytes.length; i += 16)
              bytes.sublist(i, (i + 16).clamp(0, bytes.length)),
          ]),
          200,
          headers: {
            'content-type': 'image/jpeg',
            'content-length': '${bytes.length}',
          },
        );
      });
      final relay = CastRelayGlitch(upstream);
      final client = http.Client();
      addTearDown(() async {
        client.close();
        upstream.close();
        await relay.close();
      });
      await relay.start(address: InternetAddress.loopbackIPv4);
      final playlist = await client.get(
        relay.remote(Uri.parse('https://origin.test/index.m3u8'), {}),
      );
      final response = await client.get(
        Uri.parse(playlist.body.split('\n')[2]),
      );
      expect(response.headers['content-type'], 'video/mp2t');
      expect(response.bodyBytes, segment);
      expect(response.headers['content-length'], '${segment.length}');
      final head = await client.head(Uri.parse(playlist.body.split('\n')[2]));
      expect(head.headers['content-type'], 'video/mp2t');
      expect(head.headers['content-length'], '${segment.length}');
      expect(head.bodyBytes, isEmpty);
      final separateHeaders = await client.head(
        relay.remote(Uri.parse('https://origin.test/clip.jpg'), {
          'X-Variant': 'other',
        }),
      );
      expect(separateHeaders.headers['content-type'], 'image/jpeg');
      final image = await client.get(
        relay.remote(Uri.parse('https://origin.test/image.jpg'), {}),
      );
      expect(image.headers['content-type'], 'image/jpeg');
      expect(image.bodyBytes, [0xff, 0xd8, 0xff, ...segment]);
    },
  );

  test(
    'HEAD preserves upstream length without rewriting an empty playlist',
    () async {
      final upstream = MockClient(
        (request) async => http.Response(
          '',
          200,
          headers: {
            'content-type': 'application/vnd.apple.mpegurl',
            'content-length': '123',
          },
        ),
      );
      final relay = CastRelayGlitch(upstream);
      final client = http.Client();
      addTearDown(() async {
        client.close();
        upstream.close();
        await relay.close();
      });
      await relay.start(address: InternetAddress.loopbackIPv4);
      final response = await client.head(
        relay.remote(Uri.parse('https://origin.test/index.m3u8'), {}),
      );
      expect(response.headers['content-length'], '123');
    },
  );
}
