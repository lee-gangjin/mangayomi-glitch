import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mangayomi/glitch/modules/anime/utils/playback_network_glitch.dart';
import 'package:mangayomi/glitch/services/cast/assistant_relay_glitch.dart';
import 'package:mangayomi/glitch/services/download_engine/fetch_glitch.dart';
import 'package:mangayomi/glitch/services/http/hls_owner_glitch.dart';
import 'package:media_kit/media_kit.dart';
import 'package:mangayomi/services/http/hls_proxy.dart';

final class _Sockets extends IOOverrides {}

class _SilentSocket extends StreamView<Socket> implements ServerSocket {
  _SilentSocket(this.socket)
    : port = socket.port,
      super(
        socket.transform(StreamTransformer.fromHandlers(handleDone: (_) {})),
      );
  final ServerSocket socket;
  @override
  final int port;
  @override
  InternetAddress get address => socket.address;
  @override
  Future<ServerSocket> close() => socket.close();
}

class _Idle extends Fake implements PlayerStream {
  @override
  Stream<bool> get playing => const Stream.empty();
}

class _Paused extends Fake implements Player {
  @override
  PlayerStream get stream => _Idle();
  @override
  PlayerState state = const PlayerState(playing: false);
}

void main() {
  test('lost HLS listener recovers cached, nested and new URLs', () async {
    final proxy = HlsProxyService.instance;
    final servers = <ServerSocket>[];
    final io = _Sockets();
    final client = HttpClient()..findProxy = (_) => 'DIRECT';
    addTearDown(() => client.close(force: true));
    Future<String> read(String url) async {
      final r =
          await (await client.getUrl(Uri.parse(url))
                ..persistentConnection = false)
              .close();
      final body = await utf8.decodeStream(r);
      expect(r.statusCode, 200);
      return body;
    }

    const entry = 'https://media.example/index.m3u8';
    Future<String> create() => proxy.createPlaylistUrlGlitch(entry, [
      {
        'url': entry,
        'body': '#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=100\nvideo.m3u8\n',
      },
      {
        'url': 'https://media.example/video.m3u8',
        'body': '#EXTM3U\n#EXTINF:2,\npart.ts\n#EXT-X-ENDLIST\n',
      },
    ], {});

    var upstreamHits = 0;
    final upstream = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => upstream.close(force: true));
    upstream.listen((r) {
      if (r.uri.path.endsWith('.m3u8')) upstreamHits++;
      r.response.write('#EXTM3U\n#EXTINF:2,\nold.ts\n#EXT-X-ENDLIST\n');
      r.response.close();
    });
    await IOOverrides.runZoned(
      () async {
        await resumeHlsGlitch();
        expect(servers, isEmpty);
        final first = await create();
        final old = Uri.parse(first).port;
        expect(castOriginGlitch(Uri.parse(first)), Uri.parse(entry));
        expect(
          first,
          isNot(
            contains(base64Url.encode(utf8.encode(entry)).split('=').first),
          ),
        );
        final next = await create();
        final released = await create();
        expect(await proxy.releasePlaylistUrlGlitch(released), isTrue);
        await servers.single.close();
        await expectLater(read(first), throwsA(isA<SocketException>()));
        final fresh = await Future.wait(List.generate(8, (_) => create()));
        expect(fresh.map((url) => Uri.parse(url).port).toSet(), {old});
        expect(servers, hasLength(2));
        Future<void> revoked(String url, int port) async {
          final stale = Uri.parse(url).replace(port: port);
          final response =
              await (await client.getUrl(stale)
                    ..persistentConnection = false)
                  .close();
          expect(response.statusCode, 404);
          await response.drain<void>();
        }

        await revoked(first, old);
        expect(castOriginGlitch(Uri.parse(first)), isNull);
        expect(
          await read(proxy.currentPlaylistGlitch(first)),
          contains('playlist.m3u8'),
        );
        final legacy = await proxy.createUrl(
          'http://127.0.0.1:${upstream.port}/media.m3u8',
          {},
        );
        final oldSegment = const LineSplitter().convert(await read(legacy))[2];
        final hits = upstreamHits;
        final playback = HlsPlaybackGlitch();
        final reloads = <HlsRestoreGlitch>[];
        playback.watch(first, _Paused(), reloads.add);
        addTearDown(playback.cancel);
        await servers.last.close();
        final occupied = await HttpServer.bind(
          InternetAddress.loopbackIPv4,
          old,
        );
        addTearDown(() => occupied.close(force: true));
        final paths = <String>[];
        occupied.listen((request) {
          paths.add(request.uri.toString());
          expect(request.headers.value('authorization'), isNull);
          expect(request.headers.value('cookie'), isNull);
          request.response.headers.set('x-glitch-bridge', 'not ours');
          request.response.statusCode = 204;
          request.response.close();
        });
        Future<String> play(String url) =>
            playbackUrlGlitch(url, null, isLocal: false);
        late String fetched;
        final fetch = DownloadFetchGlitch(
          MockClient((request) async {
            fetched = request.url.toString();
            expect(request.headers.containsKey('Authorization'), isFalse);
            return http.Response('data', 200);
          }),
          cancelled: () => false,
          onCancel: (_) => () {},
        );
        expect(
          utf8.decode(
            await fetch.bytes(oldSegment, {'Authorization': 'secret'}),
          ),
          'data',
        );
        expect(Uri.parse(fetched).port, isNot(old));
        final moved = await play(first);
        expect(reloads, [(url: moved, play: false)]);
        final port = Uri.parse(moved).port;
        expect(port, isNot(old));
        expect(await play(next), proxy.currentPlaylistGlitch(next));
        final nested = const LineSplitter().convert(await read(moved)).last;
        expect(Uri.parse(nested).port, port);
        expect(await read(nested), contains('127.0.0.1:$port/'));
        final newSegment = const LineSplitter().convert(
          await read(proxy.currentPlaylistGlitch(legacy)),
        )[2];
        expect(Uri.parse(newSegment).port, port);
        expect(Uri.parse(newSegment).path, isNot(Uri.parse(oldSegment).path));
        await revoked(oldSegment, port);
        await revoked(next, port);
        expect(Uri.parse(newSegment).queryParameters['url'], hasLength(22));
        expect(upstreamHits, hits);
        expect(fetched, newSegment);
        expect(await proxy.releasePlaylistUrlGlitch(next), isTrue);
        await expectLater(play(next), throwsA(isA<HttpException>()));
        await servers.last.close();
        final rebound = proxy.reboundGlitch.first;
        playback.error('tcp://127.0.0.1:$port Connection refused');
        expect(await rebound.timeout(const Duration(seconds: 3)), port);
        final latest = proxy.currentPlaylistGlitch(moved);
        expect(reloads, [
          (url: moved, play: false),
          (url: latest, play: false),
        ]);
        await revoked(moved, port);
        expect(await read(latest), contains('playlist.m3u8'));
        final reports = <String>[];
        const failure = 'Failed to open http://127.0.0.1:1';
        playback.error(failure, reports.add);
        playback.error(failure, reports.add);
        playback.error('decode failed', reports.add);
        await proxy.resumeGlitch();
        expect(reports, ['decode failed', failure]);
        expect(await playback.allowCompletion(), isTrue);
        playback.cancel();
        final playing = _Paused()..state = const PlayerState(playing: true);
        playback.watch(latest, playing, (restore) {
          reloads.add(restore);
          playback.cancel(recovering: true);
        });
        playing.state = const PlayerState(playing: false, completed: true);
        await servers.last.close();
        expect(await playback.allowCompletion(), isFalse);
        expect(reloads.last.play, isTrue);
        expect(await proxy.releasePlaylistUrlGlitch(released), isFalse);
        expect(paths, ['/glitch_health']);
      },
      serverSocketBind:
          (host, port, {backlog = 0, v6Only = false, shared = false}) async {
            final socket = await io.serverSocketBind(host, port);
            servers.add(socket);
            return servers.length == 2 ? _SilentSocket(socket) : socket;
          },
    );
  });
}
