import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/io_client.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mangayomi/models/video.dart';
import 'package:mangayomi/glitch/services/download_manager/video_download_glitch.dart';
import 'package:mangayomi/utils/extensions/string_extensions.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = null;

  test('a MIME-only probe cancels the unread response body', () async {
    var cancelled = false;
    final stream = StreamController<List<int>>(
      onCancel: () => cancelled = true,
    );
    final client = MockClient.streaming(
      (_, _) async => http.StreamedResponse(
        stream.stream,
        200,
        headers: {'content-type': 'video/mp4'},
      ),
    );
    addTearDown(client.close);
    expect(
      (await selectDownloadVideoGlitch([
        Video('https://cdn.test/play', '720p', 'watch'),
      ], client))?.hls,
      isFalse,
    );
    expect(cancelled, isTrue);
    await stream.close();
  });

  test(
    'signed playlists and resolved media URLs survive legacy filtering',
    () async {
      final client = MockClient(
        (_) async => throw StateError('No probe needed'),
      );
      addTearDown(client.close);
      for (final video in [
        Video(
          'https://cdn.test/master.m3u8?token=1',
          '720p',
          'https://cdn.test/master.m3u8?token=1',
        ),
        Video(
          'https://cdn.test/PLAYLIST.M3U#fragment',
          '720p',
          'https://source.test/watch/1',
        ),
        Video(
          'http://127.0.0.1:54758/video/token',
          '720p',
          'https://cdn.test/master.m3u8?token=1',
        ),
        Video(
          'https://cdn.test/episode.mp4?token=1',
          '720p',
          'https://source.test/watch/1',
        ),
      ]) {
        expect(
          video.originalUrl.endsWith('.m3u8') ||
              video.originalUrl.endsWith('.m3u') ||
              video.originalUrl.isMediaVideo(),
          isFalse,
        );
        final selected = await selectDownloadVideoGlitch([video], client);
        expect(selected?.video, same(video));
        expect(selected?.hls, !video.url.contains('episode.mp4'));
      }
      final mp4 = Video('https://cdn.test/file.mp4', '480p', 'watch');
      final hls = Video('https://cdn.test/file.m3u8', '720p', 'watch');
      expect(
        (await selectDownloadVideoGlitch([hls, mp4], client))?.video,
        same(mp4),
      );
    },
  );

  test('extensionless media is probed with headers and rejects HTML', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final client = IOClient();
    addTearDown(client.close);
    addTearDown(() => server.close(force: true));
    final paths = <String>[];
    server.listen((request) async {
      paths.add(request.uri.path);
      expect(request.headers.value('referer'), 'https://source.test/');
      expect(request.headers.value('range'), 'bytes=0-2047');
      if (request.uri.path == '/redirect') {
        await request.response.redirect(Uri.parse('/mime'));
        return;
      }
      final (type, body) = switch (request.uri.path) {
        '/mime' => ('application/vnd.apple.mpegurl', '#EXTM3U\n'),
        '/body' => (
          'application/octet-stream',
          '#EXTM3U\n#EXTINF:4,\nsegment.ts\n',
        ),
        '/mp4' => ('video/mp4', 'video'),
        _ => ('text/html', '<html>Not a video</html>'),
      };
      request.response.headers.set('content-type', type);
      request.response.write(body);
      await request.response.close();
    });
    Video video(String path) => Video(
      'http://127.0.0.1:${server.port}/$path',
      '720p',
      'watch',
      headers: {'Referer': 'https://source.test/'},
    );
    for (final path in ['mime', 'body', 'redirect']) {
      expect(
        (await selectDownloadVideoGlitch([
          video('html'),
          video(path),
        ], client))?.hls,
        isTrue,
      );
    }
    expect(
      (await selectDownloadVideoGlitch([video('mp4')], client))?.hls,
      isFalse,
    );
    expect(await selectDownloadVideoGlitch([video('html')], client), isNull);
    expect(paths, contains('/redirect'));
  });
}
