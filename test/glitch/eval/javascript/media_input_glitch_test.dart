import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/eval/javascript/service.dart';
import 'package:mangayomi/glitch/services/http/sni_fragment_glitch.dart';
import 'package:mangayomi/glitch/services/wireguard/exit_route_glitch.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/models/video.dart';
import 'package:mangayomi/services/http/hls_proxy.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = null;
  setUpAll(
    () => GlitchSniProxy.apply(const SniFragmentConfig(), const SniProxyDns()),
  );
  for (final fixture in ['hls_master_glitch', 'hls_variants_glitch']) {
    test(
      'independent JS extension $fixture registers plaintext lists',
      () async {
        final service = JsExtensionService(
          Source(id: fixture.hashCode, name: fixture)
            ..sourceCode = await File(
              'test/glitch/eval/javascript/fixtures/$fixture.js',
            ).readAsString(),
        );
        addTearDown(service.dispose);
        final videos = await service.getVideoList(
          'https://reader.example/episode',
        );
        expect(videos.length, fixture.contains('master') ? 1 : 2);
        final client = HttpClient();
        addTearDown(() => client.close(force: true));
        final owner = Object();
        for (final video in videos) {
          expect(video.url, startsWith('http://127.0.0.1:'));
          expect(
            video.subtitles!.single.headers!['Referer'],
            startsWith('https://reader-'),
          );
          expect(
            Track.fromJson(video.subtitles!.single.toJson()).headers,
            video.subtitles!.single.headers,
          );
          HlsProxyService.instance.claimPlaybackGlitch([video.url], owner);
          final response = await (await client.getUrl(Uri.parse(video.url)))
              .close();
          expect(response.statusCode, 200);
          final text = await utf8.decoder.bind(response).join();
          expect(text, startsWith('#EXTM3U'));
          expect(text, contains('http://127.0.0.1:'));
        }
        HlsProxyService.instance.stopPrefetchGlitch(owner);
        await expectLater(
          ExitRouteGlitch.run(
            'node:x',
            () => service.getVideoList('https://reader.example/episode'),
          ),
          throwsA(
            predicate(
              (error) => '$error'.contains(
                'Unable to register HLS playlists: Media route is not direct',
              ),
            ),
          ),
        );
      },
    );
  }
}
