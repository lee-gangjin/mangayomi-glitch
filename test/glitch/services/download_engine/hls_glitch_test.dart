import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:encrypt/encrypt.dart' as encrypt;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/io_client.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mangayomi/glitch/services/http/hls_key_glitch.dart';
import 'package:mangayomi/glitch/services/download_engine/fetch_glitch.dart';
import 'package:mangayomi/glitch/services/download_engine/hls_glitch.dart';
import 'package:mangayomi/glitch/models/download_job_glitch.dart';

void main() {
  test('segments carry the key, IV and sequence in force where they stand', () {
    final playlist = parseHlsGlitch('https://h/v/index.m3u8', '''
#EXTM3U
#EXT-X-MEDIA-SEQUENCE:7
#EXT-X-MAP:URI="init.mp4"
#EXTINF:4,
a.ts
#EXT-X-KEY:METHOD=AES-128,URI="k1",IV=0x00000000000000000000000000000102
#EXTINF:4,
b.ts
#EXT-X-KEY:METHOD=AES-128,URI="https://k/k2"
#EXTINF:4,
/c.ts
#EXT-X-KEY:METHOD=NONE
#EXTINF:4,
d.ts
''');
    final s = playlist.segments;
    expect(s.map((e) => e.url), [
      'https://h/v/init.mp4',
      'https://h/v/a.ts',
      'https://h/v/b.ts',
      'https://h/c.ts',
      'https://h/v/d.ts',
    ]);
    expect(s.map((e) => e.keyUrl), [
      null,
      null,
      'https://h/v/k1',
      'https://k/k2',
      null,
    ]);
    expect(s.map((e) => e.sequence), [-1, 7, 8, 9, 10]);
    expect(s[2].iv!.sublist(14), [1, 2]);
    expect(s[3].iv, null);
  });

  test('byte ranges and unknown ciphers are refused', () {
    expect(
      () => parseHlsGlitch('https://h/i.m3u8', '#EXT-X-BYTERANGE:10@0\na.ts'),
      throwsA(isA<DownloadFatalGlitch>()),
    );
    expect(
      () => parseHlsGlitch(
        'https://h/i.m3u8',
        '#EXT-X-KEY:METHOD=SAMPLE-AES,URI="k"\na.ts',
      ),
      throwsA(isA<DownloadFatalGlitch>()),
    );
  });

  group('separate audio', () {
    const master = '''
#EXTM3U
#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="other",NAME="Ignore",URI="other"
#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="selected",NAME="English",LANGUAGE="eng",URI="en"
#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="selected",NAME="Japanese",LANGUAGE="jpn",DEFAULT=YES,URI="ja"
#EXT-X-STREAM-INF:BANDWIDTH=300,RESOLUTION=320x180,AUDIO="selected"
video
#EXT-X-STREAM-INF:BANDWIDTH=100,AUDIO="other"
low
''';
    const url = 'https://media.example/index';
    var body = master;
    var mediaTag = '';
    var encrypted = false;
    var missing = false;
    var cancelled = false;
    late Directory root;
    late File output;
    late DownloadFetchGlitch fetch;
    final hits = <String>[];
    setUp(() async {
      root = await Directory.systemTemp.createTemp('audio-glitch-');
      output = File('${root.path}/episode.mp4')..writeAsStringSync('previous');
      hits.clear();
      encrypted = missing = cancelled = false;
      body = master;
      mediaTag = '';
      final client = MockClient((request) async {
        final name = request.url.pathSegments.last;
        hits.add(name);
        if (name == 'index') return http.Response(body, 200);
        if (name == 'key') {
          return http.Response.bytes(
            List.filled(16, hits.where((n) => n == 'key').length),
            200,
          );
        }
        if (name == 'ja' && missing) return http.Response('', 404);
        if (name.endsWith('.ts')) return http.Response('invalid', 200);
        if (!encrypted) {
          return http.Response(
            '#EXTM3U\n$mediaTag\n#EXTINF:2,\n$name.ts\n',
            200,
          );
        }
        return http.Response(
          '#EXTM3U\n#EXT-X-MEDIA-SEQUENCE:7\n'
          '#EXT-X-KEY:METHOD=AES-128,URI="key"${name == "ja" ? ",IV=0x09" : ""}\n'
          '#EXTINF:2,\n$name.ts\n#EXT-X-ENDLIST\n',
          200,
        );
      });
      addTearDown(client.close);
      fetch = DownloadFetchGlitch(
        client,
        cancelled: () => cancelled,
        onCancel: (_) => () {},
        attempts: 1,
      );
    });
    tearDown(() async => root.delete(recursive: true));

    test(
      'only the chosen group contributes keys, sequence IVs and defaults',
      () async {
        encrypted = true;
        final plan = await prepareHlsGlitch(fetch, url, null, HlsKeyGlitch({}));
        expect(plan.segments.map((s) => s.key!.first), [1, 2, 3]);
        expect(plan.segments.map((s) => s.iv!.last), [7, 7, 9]);
        expect(plan.tracks.map((t) => t.language), ['eng', 'jpn']);
        expect(plan.tracks.map((t) => t.preferred), [false, true]);
        expect(hits, isNot(contains('other')));
      },
    );

    test('new audio origins receive the route but no credentials', () async {
      body = master.replaceFirst('URI="en"', 'URI="https://audio.example/en"');
      final plan = await prepareHlsGlitch(fetch, url, {
        'Cookie': 'private',
        'x-glitch-exit': 'test',
      }, HlsKeyGlitch({}));
      expect(plan.segments[1].headers, {'x-glitch-exit': 'test'});
      expect(plan.segments.last.headers!['Cookie'], 'private');
      body = master.replaceFirst('URI="en"', 'URI="http://audio.example/en"');
      await expectLater(
        prepareHlsGlitch(fetch, url, null, HlsKeyGlitch({})),
        throwsA(isA<DownloadFatalGlitch>()),
      );
    });

    test('an in-band group stays on the original download path', () async {
      body = master.replaceAll(RegExp(r',URI="(en|ja)"'), '');
      expect((await loadHlsGlitch(fetch, url, null)).audio, isEmpty);
      expect(hits, ['index', 'video']);
    });

    for (final tag in [
      '#EXT-X-MAP:URI="init.mp4"',
      '#EXT-X-DISCONTINUITY',
      '#EXT-X-BYTERANGE:12@0',
    ]) {
      test('split video rejects $tag before publishing', () async {
        mediaTag = tag;
        final old = output.renameSync('${root.path}/episode.mkv');
        await expectLater(
          transferHlsGlitch(
            fetch: fetch,
            url: url,
            headers: null,
            output: output,
            temp: Directory('${root.path}/temp'),
            onProgress: (_) => fail('unsupported media cannot progress'),
          ),
          throwsA(isA<DownloadFatalGlitch>()),
        );
        expect(old.readAsStringSync(), 'previous');
        expect(root.listSync().map((f) => f.path), [old.path]);
      });
    }

    for (final reason in ['missing', 'undeclared', 'cancelled', 'corrupt']) {
      test('$reason audio never replaces a finished episode', () async {
        missing = reason == 'missing';
        if (reason == 'undeclared') {
          body = master.replaceFirst('AUDIO="selected"', 'AUDIO="absent"');
        }
        final progress = <double>[];
        await expectLater(
          transferHlsGlitch(
            fetch: fetch,
            url: url,
            headers: null,
            output: output,
            temp: Directory('${root.path}/temp'),
            workers: 1,
            onProgress: (value) {
              progress.add(value);
              if (reason == 'cancelled' && value > 0) cancelled = true;
            },
          ),
          throwsA(switch (reason) {
            'cancelled' => isA<DownloadCancelledGlitch>(),
            'missing' => isA<DownloadRetryGlitch>(),
            _ => isA<DownloadFatalGlitch>(),
          }),
        );
        expect(progress, isNot(contains(1)));
        expect(output.readAsStringSync(), 'previous');
        expect(root.listSync().map((f) => f.path), [output.path]);
      });
    }
  });

  group('transfer', () {
    late HttpServer server;
    late Directory directory;
    late IOClient client;
    late Map<String, int> hits;
    late Set<String> expired;
    late Set<int> pages;
    late List<Map<String, String?>> requestHeaders;
    var token = 1;
    var reverse = false;
    final key = Uint8List.fromList(List.generate(16, (i) => i + 1));
    final parts = [
      for (var i = 0; i < 6; i++)
        Uint8List.fromList(
          List.generate(4096 + i * 16, (j) => (i * 31 + j) % 256),
        ),
    ];

    Uint8List sealed(int index) {
      final iv = Uint8List(16);
      ByteData.view(iv.buffer).setUint64(8, index);
      return encrypt
          .AES(encrypt.Key(key), mode: encrypt.AESMode.cbc)
          .encrypt(parts[index], iv: encrypt.IV(iv))
          .bytes;
    }

    DownloadFetchGlitch fetch() => DownloadFetchGlitch(
      client,
      cancelled: () => false,
      onCancel: (_) => () {},
      pause: (_, {retryAfter}) => Duration.zero,
    );

    setUp(() async {
      directory = await Directory.systemTemp.createTemp('hls-glitch-');
      client = IOClient(HttpClient());
      hits = {};
      expired = {};
      pages = {};
      requestHeaders = [];
      token = 1;
      reverse = false;
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((request) async {
        requestHeaders.add({
          'cookie': request.headers.value('cookie'),
          'referer': request.headers.value('referer'),
        });
        final path = request.uri.path;
        hits[path] = (hits[path] ?? 0) + 1;
        final response = request.response;
        if (path == '/master.m3u8') {
          response.write(
            '#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=1\nmedia.m3u8\n',
          );
        } else if (path == '/media.m3u8') {
          response.write('#EXTM3U\n#EXT-X-KEY:METHOD=AES-128,URI="key"\n');
          for (var i = 0; i < parts.length; i++) {
            final index = reverse ? parts.length - 1 - i : i;
            response.write('#EXTINF:4,\nseg$index.ts?t=$token\n');
          }
          response.write('#EXT-X-ENDLIST\n');
        } else if (path == '/key') {
          response.add(key);
        } else {
          final index = int.parse(path.substring(4, path.length - 3));
          if (expired.contains(request.uri.toString())) {
            response.statusCode = 403;
          } else if (pages.contains(index)) {
            response.write('<!DOCTYPE html><html>busy</html>');
          } else {
            response.add(sealed(index));
          }
        }
        await response.close();
      });
    });

    tearDown(() async {
      client.close();
      await server.close(force: true);
      await directory.delete(recursive: true);
    });

    String url() => 'http://127.0.0.1:${server.port}/master.m3u8';
    Uint8List whole() =>
        Uint8List.fromList([for (final part in parts) ...part]);

    test('a variant is followed, decrypted and merged', () async {
      final output = File('${directory.path}/e.mp4');
      final temp = Directory('${directory.path}/.tmp');
      final seen = <double>[];
      await transferHlsGlitch(
        fetch: fetch(),
        url: url(),
        headers: const {'Cookie': 'session=fixture', 'Referer': 'fixture'},
        output: output,
        temp: temp,
        onProgress: seen.add,
      );
      expect(output.readAsBytesSync(), whole());
      expect(temp.existsSync(), false);
      expect(seen.last, 1);
      expect(hits['/key'], 1);
      expect(
        requestHeaders,
        everyElement({'cookie': 'session=fixture', 'referer': 'fixture'}),
      );
    });

    test('keys given by address are used without fetching them', () async {
      final output = File('${directory.path}/e.mp4');
      await transferHlsGlitch(
        fetch: fetch(),
        url: url(),
        headers: {
          'X-Hls-Keys': jsonEncode({
            'http://127.0.0.1:${server.port}/key': [
              for (final byte in key) byte.toRadixString(16).padLeft(2, '0'),
            ].join(),
          }),
        },
        output: output,
        temp: Directory('${directory.path}/.tmp'),
        onProgress: (_) {},
      );
      expect(output.readAsBytesSync(), whole());
      expect(hits['/key'], null);
    });

    test('a reordered refresh cannot splice the remaining segments', () async {
      final output = File('${directory.path}/e.mp4');
      expired.add('/seg2.ts?t=1');
      await expectLater(
        transferHlsGlitch(
          fetch: fetch(),
          url: url(),
          headers: null,
          output: output,
          temp: Directory('${directory.path}/.tmp'),
          workers: 1,
          onProgress: (_) {
            reverse = true;
            token = 2;
          },
        ),
        throwsA(isA<DownloadRetryGlitch>()),
      );
      expect(output.existsSync(), false);
      expect(hits['/seg3.ts'], isNull);
    });

    test('a quality change discards incompatible segments', () async {
      final temp = Directory('${directory.path}/.tmp');
      final output = File('${directory.path}/e.mp4');
      Future<void> download(int quality) => transferHlsGlitch(
        fetch: fetch(),
        url: '${url()}?quality=$quality',
        headers: null,
        output: output,
        temp: temp,
        workers: 1,
        onProgress: (_) {},
      );
      expired.add('/seg2.ts?t=1');
      await expectLater(download(720), throwsA(isA<DownloadRetryGlitch>()));
      File('${temp.path}/TS_1.ts').writeAsBytesSync([42]);
      expired.clear();
      await download(1080);
      expect(hits['/seg0.ts'], 2);
      expect(output.readAsBytesSync(), whole());
    });

    test('segments already on disk are not fetched again', () async {
      final output = File('${directory.path}/e.mp4');
      final temp = Directory('${directory.path}/.tmp')..createSync();
      expired.add('/seg2.ts?t=1');
      await expectLater(
        transferHlsGlitch(
          fetch: fetch(),
          url: url(),
          headers: null,
          output: output,
          temp: temp,
          workers: 1,
          onProgress: (_) {},
        ),
        throwsA(isA<DownloadRetryGlitch>()),
      );
      final raw = File('${temp.path}/TS_3.ts.raw');
      await raw.writeAsBytes(sealed(2));
      await File('${raw.path}.complete-glitch').writeAsString(
        jsonEncode({
          'url': 'http://127.0.0.1:${server.port}/seg2.ts?t=2',
          'size': raw.lengthSync(),
          'extension': '',
        }),
      );
      hits.clear();
      token = 2;
      await transferHlsGlitch(
        fetch: fetch(),
        url: url(),
        headers: null,
        output: output,
        temp: temp,
        onProgress: (_) {},
      );
      expect(output.readAsBytesSync(), whole());
      expect(hits['/seg0.ts'], null);
      expect(hits['/seg1.ts'], null);
      expect(hits['/seg2.ts'], null);
    });

    test(
      'an expired segment address is replaced from a fresh playlist',
      () async {
        final output = File('${directory.path}/e.mp4');
        expired.add('/seg3.ts?t=1');
        var loads = 0;
        final watch = server.port;
        final running = transferHlsGlitch(
          fetch: fetch(),
          url: url(),
          headers: null,
          output: output,
          temp: Directory('${directory.path}/.tmp'),
          onProgress: (_) {
            if (loads++ == 0) token = 2;
          },
          workers: 1,
        );
        await running;
        expect(watch, server.port);
        expect(output.readAsBytesSync(), whole());
        expect(hits['/media.m3u8'], 2);
      },
    );

    test('a web page served in place of a segment is not merged', () async {
      pages.add(2);
      final temp = Directory('${directory.path}/.tmp');
      await expectLater(
        transferHlsGlitch(
          fetch: fetch(),
          url: url(),
          headers: null,
          output: File('${directory.path}/e.mp4'),
          temp: temp,
          onProgress: (_) {},
          workers: 1,
        ),
        throwsA(isA<DownloadRetryGlitch>()),
      );
      expect(File('${temp.path}/TS_3.ts').existsSync(), false);
      expect(File('${temp.path}/TS_3.ts.raw').existsSync(), false);
      expect(File('${directory.path}/e.mp4').existsSync(), false);
    });

    test('a segment that stays refused fails and keeps the rest', () async {
      final temp = Directory('${directory.path}/.tmp');
      expired.addAll(['/seg3.ts?t=1']);
      await expectLater(
        transferHlsGlitch(
          fetch: fetch(),
          url: url(),
          headers: null,
          output: File('${directory.path}/e.mp4'),
          temp: temp,
          onProgress: (_) {},
          workers: 1,
        ),
        throwsA(isA<DownloadRetryGlitch>()),
      );
      expect(File('${temp.path}/TS_3.ts').existsSync(), true);
      expect(File('${directory.path}/e.mp4').existsSync(), false);
    });
  });

  test('temporary paths stay short and distinguish stream variants', () {
    final url = 'https://example.com/${List.filled(300, 'episode').join()}';
    expect(hlsTempNameGlitch(url).length, lessThan(32));
    expect(hlsTempNameGlitch(url), hlsTempNameGlitch(url));
    expect(hlsTempNameGlitch('$url/other'), isNot(hlsTempNameGlitch(url)));
    expect(
      hlsTempNameGlitch('7:https://cdn.example/a/index.m3u8'),
      '.tmp_hls_3f18620a9856ab5b',
    );
  });

  test('merge uses playlist order and ignores leftover files', () async {
    final dir = await Directory.systemTemp.createTemp('hls_test');
    addTearDown(() => dir.delete(recursive: true));
    await File('${dir.path}/TS_2.ts').writeAsBytes([2]);
    await File('${dir.path}/TS_1.ts').writeAsBytes([1]);
    await File('${dir.path}/TS_3.ts').writeAsBytes([99]);
    final output = '${dir.path}/video.mp4';
    await mergeHlsSegmentsGlitch(output, dir.path, 2);
    expect(await File(output).readAsBytes(), [1, 2]);
  });

  test('failed merge preserves output and removes partial output', () async {
    final dir = await Directory.systemTemp.createTemp('hls_test');
    addTearDown(() => dir.delete(recursive: true));
    await File('${dir.path}/TS_1.ts').writeAsBytes([1]);
    final output = '${dir.path}/video.mp4';
    await File(output).writeAsBytes([42]);
    await expectLater(
      mergeHlsSegmentsGlitch(output, dir.path, 2),
      throwsStateError,
    );
    expect(await File(output).readAsBytes(), [42]);
    expect(await File('$output.part').exists(), isFalse);
  });

  test('resolves ordinary playlist references relative to the playlist', () {
    expect(
      resolveHlsReferenceGlitch(
        'https://cdn.example/video/master.m3u8',
        'segments/1.ts',
      ),
      'https://cdn.example/video/segments/1.ts',
    );
    expect(
      resolveHlsReferenceGlitch(
        'https://cdn.example/video/master.m3u8',
        '/segments/1.ts',
      ),
      'https://cdn.example/segments/1.ts',
    );
  });

  test('roots Mihon video proxy references at the video route', () {
    expect(
      resolveHlsReferenceGlitch(
        'http://127.0.0.1:54758/video/master-token',
        'video/variant-token.m3u8',
      ),
      'http://127.0.0.1:54758/video/variant-token.m3u8',
    );
    expect(
      resolveHlsReferenceGlitch(
        'http://127.0.0.1:54758/video/master-token.m3u8',
        '/video/segment-token.ts',
      ),
      'http://127.0.0.1:54758/video/segment-token.ts',
    );
  });

  test('selects the highest-bandwidth master playlist variant', () {
    const body = '''
#EXTM3U
#EXT-X-STREAM-INF:BANDWIDTH=800000
low/index.m3u8
#EXT-X-STREAM-INF:BANDWIDTH=2400000
high/index.m3u8
''';

    expect(
      selectHlsVariantGlitch('https://cdn.example/master.m3u8', body),
      'https://cdn.example/high/index.m3u8',
    );
    expect(
      selectHlsVariantGlitch(
        'https://cdn.example/media.m3u8',
        '#EXTM3U\n#EXTINF:4,\nsegment.ts\n',
      ),
      isNull,
    );
  });
}
