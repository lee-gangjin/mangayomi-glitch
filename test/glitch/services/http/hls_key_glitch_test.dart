import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/glitch/services/http/hls_key_glitch.dart';
import 'package:mangayomi/services/http/hls_proxy.dart';

void main() {
  test(
    'serves override keys locally without forwarding the private header',
    () async {
      final upstream = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => upstream.close(force: true));
      final paths = <String>[];
      upstream.listen((request) async {
        paths.add(request.uri.path);
        expect(request.headers.value('x-hls-key'), isNull);
        expect(request.headers.value('referer'), 'https://example.com/');
        request.response.write(
          '#EXTM3U\n#EXT-X-KEY:METHOD=AES-128,URI="key"\n',
        );
        await request.response.close();
      });
      final client = HttpClient();
      addTearDown(() => client.close(force: true));
      final local = await HlsProxyService.instance.createUrl(
        'http://127.0.0.1:${upstream.port}/media.m3u8',
        {
          'x-HLS-key': '000102030405060708090a0b0c0d0e0f',
          'Referer': 'https://example.com/',
        },
      );
      final playlist = await _readText(client, local);
      final keyUrl = Uri.parse(
        RegExp(r'URI="([^"]+)"').firstMatch(playlist)!.group(1)!,
      );
      for (final method in ['GET', 'HEAD']) {
        final request = await client.openUrl(method, keyUrl);
        final response = await request.close();
        expect(response.statusCode, HttpStatus.ok);
        expect(response.contentLength, 16);
        expect(
          response.headers.contentType?.mimeType,
          'application/octet-stream',
        );
        final bytes = await response.fold<List<int>>(
          [],
          (all, chunk) => all..addAll(chunk),
        );
        expect(bytes, method == 'HEAD' ? <int>[] : List.generate(16, (i) => i));
      }
      expect(paths, ['/media.m3u8']);
      for (final invalid in ['', '00', 'gg' * 16]) {
        await expectLater(
          HlsProxyService.instance.createUrl('https://example.com/a.m3u8', {
            'X-Hls-Key': invalid,
          }),
          throwsFormatException,
        );
      }
    },
  );
  test(
    'keys addressed by URI are served per address; others fall back',
    () async {
      final upstream = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => upstream.close(force: true));
      final paths = <String>[];
      upstream.listen((request) async {
        paths.add(request.uri.toString());
        expect(request.headers.value('x-hls-keys'), isNull);
        if (request.uri.path == '/media.m3u8') {
          request.response.write(
            '#EXTM3U\n'
            '#EXT-X-KEY:METHOD=AES-128,URI="/k?p=0"\n#EXTINF:1,\na.ts\n'
            '#EXT-X-KEY:METHOD=AES-128,URI="k?p=1"\n#EXTINF:1,\nb.ts\n'
            '#EXT-X-KEY:METHOD=AES-128,URI="/k?p=2"\n#EXTINF:1,\nc.ts\n',
          );
        } else {
          request.response.add(List.filled(16, 9));
        }
        await request.response.close();
      });
      final client = HttpClient();
      addTearDown(() => client.close(force: true));
      final origin = 'http://127.0.0.1:${upstream.port}';
      final local = await HlsProxyService.instance.createUrl(
        '$origin/media.m3u8',
        {
          'X-Hls-Keys': jsonEncode({
            '$origin/k?p=0': '00' * 16,
            '$origin/k?p=1': '11' * 16,
          }),
        },
      );
      final playlist = await _readText(client, local);
      final keys = <List<int>>[];
      for (final match in RegExp(r'URI="([^"]+)"').allMatches(playlist)) {
        final request = await client.getUrl(Uri.parse(match.group(1)!));
        final response = await request.close();
        keys.add(
          await response.fold<List<int>>([], (all, c) => all..addAll(c)),
        );
      }
      expect(keys, [
        List.filled(16, 0),
        List.filled(16, 0x11),
        List.filled(16, 9),
      ]);
      expect(paths, ['/media.m3u8', '/k?p=2']);
      final both = HlsKeyGlitch({
        'X-Hls-Key': 'aa' * 16,
        'x-hls-keys': jsonEncode({'https://h/k?p=1': 'bb' * 16}),
        'Referer': 'r',
      });
      expect(both.headers, {'Referer': 'r'});
      expect(both.of('https://h/k?p=1'), List.filled(16, 0xbb));
      expect(both.of(Uri.parse('https://h/k?p=7')), List.filled(16, 0xaa));
      expect(HlsKeyGlitch({'Referer': 'r'}).of('https://h/k'), isNull);
      for (final invalid in [
        'not json',
        '[]',
        jsonEncode({'k': '00' * 16}),
        jsonEncode({'https://h/k': '00'}),
        jsonEncode({'https://h/k': 7}),
      ]) {
        expect(
          () => HlsKeyGlitch({'X-Hls-Keys': invalid}),
          throwsFormatException,
        );
      }
    },
  );

  test('downloads keep the override key and drop the header', () {
    final headers = {
      'X-Hls-Key': '000102030405060708090a0b0c0d0e0f',
      'Referer': 'https://example.com/',
    };
    expect(HlsKeyGlitch.strip(headers), {'Referer': 'https://example.com/'});
    expect(HlsKeyGlitch(headers).key, List.generate(16, (i) => i));
    expect(HlsKeyGlitch.strip(null), isNull);
    expect(HlsKeyGlitch({'Referer': 'x'}).key, isNull);
  });
}

Future<String> _readText(HttpClient client, String url) async {
  final request = await client.getUrl(Uri.parse(url));
  final response = await request.close();
  expect(response.statusCode, HttpStatus.ok);
  return utf8.decoder.bind(response).join();
}
