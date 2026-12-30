import 'dart:io';
import 'dart:isolate';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/glitch/services/http/hls_owner_glitch.dart';
import 'package:mangayomi/glitch/services/http/sni_fragment_glitch.dart';
import 'package:mangayomi/glitch/services/wireguard/exit_route_glitch.dart';
import 'package:mangayomi/glitch/services/wireguard/exit_store_glitch.dart';
import 'package:mangayomi/services/http/hls_proxy.dart';

const _media =
    '#EXTM3U\n#EXT-X-TARGETDURATION:2\n#EXTINF:2,\nsegment.ts\n#EXT-X-ENDLIST\n';

Future<void> _worker(List<Object?> message) async {
  final [reply as SendPort, exit as String?, upstream as String?] = message;
  final commands = ReceivePort();
  final proxy = HlsProxyService.instance;
  const entry = 'http://media.example/index.m3u8';
  Future<Object?> attempt(Future<Object?> Function() call) async {
    try {
      return await ExitRouteGlitch.run(exit, call);
    } catch (error) {
      return 'error: $error';
    }
  }

  reply.send([
    commands.sendPort,
    await attempt(
      () => proxy.createPlaylistUrlGlitch(entry, [
        {'url': entry, 'body': _media},
      ], {}),
    ),
    if (upstream != null) await attempt(() => proxy.createUrl(upstream, {})),
  ]);
  await for (final url in commands) {
    reply.send(await proxy.releasePlaylistUrlGlitch(url as String));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = null;
  setUpAll(
    () => GlitchSniProxy.apply(const SniFragmentConfig(), const SniProxyDns()),
  );

  Future<int> status(String url) async {
    final client = HttpClient();
    try {
      final response = await (await client.getUrl(Uri.parse(url))).close();
      await response.drain<void>();
      return response.statusCode;
    } on SocketException {
      return 0;
    } finally {
      client.close(force: true);
    }
  }

  test(
    'a session made in a worker isolate belongs to the player isolate',
    () async {
      ownHlsGlitch();
      addTearDown(() => ownHlsGlitch(false));
      final exitProxy = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final routed = <String>[];
      exitProxy.listen((request) {
        routed.add('${request.uri}');
        request.response.statusCode = HttpStatus.notFound;
        request.response.close();
      });
      final lookup = ExitRouteGlitch.lookup;
      ExitRouteGlitch.lookup = (_) => exitProxy.port;
      addTearDown(() {
        ExitRouteGlitch.lookup = lookup;
        return exitProxy.close(force: true);
      });
      final replies = ReceivePort();
      final answers = replies.asBroadcastStream();
      final worker = await Isolate.spawn(_worker, [
        replies.sendPort,
        null,
        null,
      ]);
      addTearDown(() => worker.kill(priority: Isolate.immediate));
      final [commands as SendPort, url as String] = await answers.first as List;
      expect(await status(url), 200);

      final owner = Object();
      HlsProxyService.instance.claimPlaybackGlitch([url], owner);
      HlsProxyService.instance.stopPrefetchGlitch(owner);
      expect(await status(url), 404);

      final second = Isolate.spawn(_worker, [replies.sendPort, null, null]);
      final [_, other as String] = await answers.first as List;
      (await second).kill(priority: Isolate.immediate);
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(await status(other), 200);
      commands.send(other);
      expect(await answers.first, isTrue);
      expect(await status(other), 404);

      const legacy = 'http://media.example/legacy.m3u8';
      final exited = await Isolate.spawn(_worker, [
        replies.sendPort,
        'node:x',
        legacy,
      ]);
      final [_, refused as String, proxied as String] =
          await answers.first as List;
      exited.kill(priority: Isolate.immediate);
      expect(
        refused,
        'error: FormatException: Unable to register HLS playlists: Media route is not direct',
      );
      await status(proxied);
      expect(routed, contains(legacy));
      replies.close();
    },
  );

  test('a session stops serving once its source gets an exit', () async {
    ExitRouteGlitch.ambientSource = 7;
    addTearDown(() {
      ExitRouteGlitch.ambientSource = null;
      sourceExitFileGlitch.current = const {};
    });
    const entry = 'http://media.example/index.m3u8';
    final url = await HlsProxyService.instance.createPlaylistUrlGlitch(entry, [
      {'url': entry, 'body': _media},
    ], {});
    addTearDown(() => HlsProxyService.instance.releasePlaylistUrlGlitch(url));
    expect(await status(url), 200);
    sourceExitFileGlitch.current = const {8: 'node:x'};
    expect(await status(url), 200);
    sourceExitFileGlitch.current = const {7: 'node:x'};
    expect(await status(url), 404);
  });
}
