import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:http/io_client.dart';
import 'package:mangayomi/glitch/services/download_engine/fetch_glitch.dart';
import 'package:mangayomi/glitch/services/download_engine/transport_glitch.dart';
import 'package:mangayomi/glitch/services/download_manager/downloaded_video_glitch.dart';
import 'package:mangayomi/glitch/services/video_inputs_glitch.dart';
import 'package:mangayomi/models/page.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:mangayomi/glitch/modules/anime/subtitle_translation_player_glitch.dart';
import 'package:mangayomi/glitch/modules/anime/utils/subtitle_tracks_glitch.dart';
import 'package:mangayomi/glitch/modules/anime/utils/playback_network_glitch.dart';
import 'package:mangayomi/glitch/services/http/media_request_glitch.dart';
import 'package:mangayomi/glitch/services/http/sni_fragment_glitch.dart';
import 'package:mangayomi/glitch/services/translate/ai_api_glitch.dart';
import 'package:mangayomi/glitch/services/translate/subtitle_document_glitch.dart';
import 'package:mangayomi/models/video.dart' as vid;
import 'package:mangayomi/services/http/hls_proxy.dart';

import '../../services/translate/serve_glitch.dart';
import 'fixtures/player_harness_glitch.dart';

class _Paths extends PathProviderPlatform {
  _Paths(this.path);
  final String path;
  @override
  Future<String?> getTemporaryPath() async => path;
  @override
  Future<String?> getApplicationSupportPath() async => path;
  @override
  Future<String?> getApplicationCachePath() async => path;
}

void main() {
  final media = Platform.environment['GLITCH_HLS_INPUT_MEDIA'];
  final library = Platform.environment['GLITCH_LIBMPV'];
  setUpAll(isolatePlayerHarnessGlitch);
  setUpAll(
    () => GlitchSniProxy.apply(const SniFragmentConfig(), const SniProxyDns()),
  );
  for (final libass in [false, true]) {
    test(
      'real player switches HLS quality/audio, seeks, translates ASS and closes, libass=$libass',
      () async {
        HttpOverrides.global = null;
        final root = Platform.environment['HOME']!;
        final run = Directory('$root/hls-run-$pid-$libass')..createSync();
        PathProviderPlatform.instance = _Paths(run.path);
        MediaKit.ensureInitialized(libmpv: library);
        final files = <String, File>{};
        await for (final entry in Directory(media!).list(recursive: true)) {
          if (entry is File) files[entry.path.substring(media.length)] = entry;
        }
        var subtitleGets = 0, apiCalls = 0;
        var subtitleReferer = '';
        final server = await serveGlitch((request) async {
          final file = files[request.uri.path];
          if (file == null) {
            request.response.statusCode = 404;
          } else {
            final subtitle = request.uri.path.endsWith('.ass');
            expect(
              request.headers.value('referer'),
              subtitle ? subtitleReferer : 'https://video-reader.example/',
            );
            if (subtitle) subtitleGets++;
            final bytes = await file.readAsBytes();
            request.response.contentLength = bytes.length;
            request.response.add(bytes);
          }
          await request.response.close();
        });
        MediaRequestGlitch transport() => MediaRequestGlitch(
          lookup: (_) async => [InternetAddress('8.8.8.8')],
          connect: (_, _) =>
              Socket.startConnect(InternetAddress.loopbackIPv4, server.port),
        );
        final api = await serveAiApiGlitch((request) async {
          apiCalls++;
          final body =
              jsonDecode(await utf8.decoder.bind(request).join()) as Map;
          final message = (body['messages'] as List).last as Map;
          final segments =
              (jsonDecode(message['content'] as String) as Map)['segments']
                  as List;
          request.response.write(
            jsonEncode({
              'choices': [
                {
                  'finish_reason': 'stop',
                  'message': {
                    'content': jsonEncode({
                      'segments': [
                        for (final segment in segments)
                          {
                            'id': segment['id'],
                            'text': 'translated ${segment['text']}',
                          },
                      ],
                    }),
                  },
                },
              ],
            }),
          );
          await request.response.close();
        });
        aiApiPresetKeyGlitch(aiApiCompatibleGlitch, '');
        aiApiSettingGlitch.file = () async => File('$root/hls-ai-$libass.json');
        await aiApiSettingGlitch.save(
          AiApiSettingGlitch(
            models: {aiApiCompatibleGlitch: 'mock'},
            compatibleUrl: 'http://127.0.0.1:${api.port}/v1/',
          ),
        );
        await aiApiSettingGlitch.reload();
        const origin = 'http://media.example';
        final inputs = [
          for (final name in ['low', 'high', 'en', 'ja'])
            {
              'url': '$origin/$name/index.m3u8',
              'body': await files['/$name/index.m3u8']!.readAsString(),
            },
          for (final name in ['low', 'high'])
            {
              'url': '$origin/$name.m3u8',
              'body':
                  '#EXTM3U\n#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="audio",NAME="English",LANGUAGE="eng",DEFAULT=YES,AUTOSELECT=YES,URI="en/index.m3u8"\n#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="audio",NAME="Japanese",LANGUAGE="jpn",DEFAULT=NO,AUTOSELECT=YES,URI="ja/index.m3u8"\n#EXT-X-STREAM-INF:BANDWIDTH=200000,RESOLUTION=${name == 'high' ? '320x180' : '160x90'},AUDIO="audio"\n$name/index.m3u8\n',
            },
        ];
        final urls = [
          for (final name in ['low', 'high'])
            await HlsProxyService.instance.createPlaylistUrlGlitch(
              '$origin/$name.m3u8',
              inputs,
              {
                origin: {'Referer': 'https://video-reader.example/'},
              },
              client: transport(),
            ),
        ];
        final player = Player(
          configuration: PlayerConfiguration(
            vo: 'null',
            osc: false,
            libass: libass,
          ),
        );
        final native = player.platform as NativePlayer;
        final translation = subtitleTranslationPlayerGlitch(player)
          ..provider = aiApiCompatibleGlitch;
        addTearDown(() async {
          subtitleTracksGlitch(player).reset();
          HlsProxyService.instance.stopPrefetchGlitch(player);
          await translation.close();
          await player.dispose();
        });
        claimPlaybackInputsGlitch([
          for (final url in urls) vid.Video(url, '', ''),
        ], player);
        await native.setProperty('ao', 'null');
        await native.setProperty('vid', 'auto');
        await player.setVolume(0);
        Future<void> until(Future<bool> Function() condition) async {
          for (var i = 0; i < 160; i++) {
            if (await condition()) return;
            await Future<void>.delayed(const Duration(milliseconds: 50));
          }
          fail(
            'Synthetic player condition timed out (${translation.error.runtimeType})',
          );
        }

        for (final (index, url) in urls.indexed) {
          await player.open(Media(url), play: false);
          await until(() async => player.state.duration > Duration.zero);
          await player.play();
          await until(
            () async =>
                (int.tryParse(await native.getProperty('width')) ?? 0) ==
                (index == 0 ? 160 : 320),
          );
          await player.seek(const Duration(seconds: 4));
          await until(() async => player.state.position.inSeconds >= 4);
          final audios = player.state.tracks.audio
              .where((t) => t.id != 'no' && t.id != 'auto')
              .toList();
          expect(audios.length, greaterThanOrEqualTo(2));
          await player.setAudioTrack(audios.last);
          await until(
            () async => (await native.getProperty('aid')) == audios.last.id,
          );
          await player.pause();
        }
        const subtitleUrl = 'http://subtitle.example/english.ass';
        final registry = subtitleTracksGlitch(player);
        for (final selected in [1, 0, 1]) {
          registry.reset();
          await player.open(Media(urls[selected]), play: false);
          await until(() async => player.state.duration > Duration.zero);
          subtitleReferer = 'https://subtitle-$selected.example/';
          registry.configure([
            for (final (index, url) in urls.indexed)
              vid.Video(
                url,
                '$index',
                '',
                headers: {'Referer': 'wrong video fallback'},
                subtitles: [
                  vid.Track(
                    file: subtitleUrl,
                    label: 'English',
                    headers: {'Referer': 'https://subtitle-$index.example/'},
                  ),
                ],
              ),
          ], urls[selected]);
          final track = SubtitleTrack.uri(subtitleUrl, title: 'English');
          await registry.readRemote(track, client: transport());
          await setSubtitleTrackGlitch(player, track);
          await player.seek(const Duration(seconds: 2));
          await player.play();
          await until(
            () async =>
                (await native.getProperty('sub-text'))
                    .contains('Synthetic dialogue'),
          );
          for (final mode in [
            SubtitleTranslationModeGlitch.translated,
            SubtitleTranslationModeGlitch.bilingual,
          ]) {
            await translation.setMode(
              mode,
              headers: {'Referer': 'wrong fallback'},
            );
            final expected = mode == SubtitleTranslationModeGlitch.bilingual
                ? 'Synthetic dialogue\ntranslated Synthetic dialogue'
                : 'translated Synthetic dialogue';
            await until(
              () async =>
                  (await native.getProperty('sub-text')).contains(expected),
            );
            if (mode == SubtitleTranslationModeGlitch.bilingual) {
              expect(
                await native.getProperty('sub-text'),
                contains('Synthetic dialogue\ntranslated Synthetic dialogue'),
              );
            }
          }
          expect(subtitleGets, greaterThan(0));
          expect(apiCalls, greaterThan(0));
          await translation.stop();
          expect(registry.canonical(player.state.track.subtitle), track);
        }
        expect(subtitleGets, 3);
        final old = File('${run.path}/episode.mp4')..writeAsStringSync('old');
        final download = IOClient(HttpClient());
        addTearDown(download.close);
        final transfer = DownloadTransferGlitch(
          kind: 'hls',
          files: [PageUrl(urls.last, fileName: old.path)],
          temp: Directory('${run.path}/tmp'),
        );
        Future<void> save() => const DartDownloadTransportGlitch().transfer(
          transfer,
          DownloadFetchGlitch(
            download,
            cancelled: () => false,
            onCancel: (_) => () {},
          ),
          (_) {},
        );
        await save();
        expect(old.existsSync(), isFalse);
        final sidecar = Directory('${run.path}/episode_subtitles')
          ..createSync();
        await files['/english.ass']!.copy('${sidecar.path}/English.srt');
        await player.stop();
        HlsProxyService.instance.stopPrefetchGlitch(player);
        final client = HttpClient();
        addTearDown(() => client.close(force: true));
        final response = await (await client.getUrl(Uri.parse(urls.last)))
            .close();
        expect(response.statusCode, 404);
        await response.drain<void>();
        registry.reset();
        await save();
        final local = downloadedVideoGlitch([run], 'episode')!;
        expect(local.path, '${run.path}/episode.mkv');
        final subtitles = offlineSubtitlesGlitch(
          '${run.path}/chapter',
          p.withoutExtension(local.path),
        );
        expect(subtitles.single.label, 'English');
        await player.open(Media(local.path), play: false);
        await until(() async => player.state.duration.inSeconds >= 13);
        await player.play();
        await until(() async => player.state.position.inMilliseconds > 100);
        final video = player.state.tracks.video.singleWhere(
          (v) => v.id != 'no' && v.id != 'auto',
        );
        expect(video.language, isNot('eng'));
        final saved = player.state.tracks.audio
            .where((a) => a.id != 'no' && a.id != 'auto')
            .toList();
        expect(saved.map((a) => a.language), ['eng', 'jpn']);
        expect(saved.map((a) => a.isDefault), [true, false]);
        await player.setAudioTrack(saved.last);
        await setSubtitleTrackGlitch(
          player,
          SubtitleTrack.uri(subtitles.single.file!),
        );
        await player.seek(const Duration(seconds: 7));
        await until(
          () async =>
              player.state.position.inSeconds >= 7 &&
              await native.getProperty('aid') == saved.last.id &&
              (await native.getProperty('sub-text'))
                  .contains('Synthetic dialogue'),
        );
      },
      skip: media == null || library == null,
      timeout: const Timeout(Duration(minutes: 2)),
    );
  }
}
