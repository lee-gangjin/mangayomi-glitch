import 'fixtures/player_harness_glitch.dart';

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/utils/extension_request.dart';
import 'package:mangayomi/glitch/services/wireguard/exit_route_glitch.dart';
import 'package:media_kit/media_kit.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:mangayomi/glitch/modules/anime/subtitle_translation_player_glitch.dart';
import 'package:mangayomi/glitch/modules/anime/utils/subtitle_tracks_glitch.dart';
import 'package:mangayomi/models/video.dart' as vid;
import 'package:mangayomi/glitch/services/translate/ai_api_glitch.dart';
import 'package:mangayomi/glitch/services/translate/subtitle_document_glitch.dart';

import '../../services/translate/serve_glitch.dart';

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
  final video = Platform.environment['GLITCH_SUBTITLE_VIDEO'];
  final library = Platform.environment['GLITCH_LIBMPV'];
  setUpAll(isolatePlayerHarnessGlitch);
  test(
    'a subtitle read for translation uses the exit node of its source',
    () async {
      HttpOverrides.global = null;
      final exit = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => exit.close(force: true));
      final asked = <String>[];
      exit.listen((request) async {
        asked.add(
          '${request.requestedUri} ${request.headers.value('referer')}',
        );
        expect(request.headers.value(exitHeaderGlitch), isNull);
        request.response.write('text');
        await request.response.close();
      });
      final lookup = ExitRouteGlitch.lookup;
      addTearDown(() => ExitRouteGlitch.lookup = lookup);
      ExitRouteGlitch.lookup = (name) => name == 'node:x' ? exit.port : null;
      expect(
        await openSubtitleAddressGlitch(
          Uri.parse('http://subtitle.example/a.srt'),
          ExitRouteGlitch.stamp({'Referer': 'synthetic'}, 'node:x'),
          GlitchRequestCancellation(),
          (_, body) => utf8.decoder.bind(body).join(),
        ),
        'text',
      );
      expect(asked, ['http://subtitle.example/a.srt synthetic']);
      await expectLater(
        openSubtitleAddressGlitch(
          Uri.parse('http://subtitle.example/a.srt'),
          ExitRouteGlitch.stamp(null, 'node:stopped'),
          GlitchRequestCancellation(),
          (_, body) => utf8.decoder.bind(body).join(),
        ),
        throwsA(isA<ExitUnavailableGlitch>()),
      );
      expect(asked.length, 1);
    },
  );
  test(
    'real mpv preserves source selection, modes, seeking, sync and off restoration',
    () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      HttpOverrides.global = null;
      final root = Directory(Platform.environment['HOME']!);
      expect(root.path, contains('glitch-translation-task_'));
      PathProviderPlatform.instance = _Paths(root.path);
      MediaKit.ensureInitialized(libmpv: library);
      var calls = 0;
      var expectedInstructions = 'anime only';
      var subtitleStatus = 200;
      String? subtitleHeader;
      const vtt =
          'WEBVTT\n\ncue-id\n00:00.000 --> 00:09.000 align:start\n<i>Remote</i>\n';
      const ass =
          '[Script Info]\nScriptType: v4.00+\nPlayResX: 160\nPlayResY: 90\n[V4+ Styles]\nFormat: Name, Fontname, Fontsize, PrimaryColour, SecondaryColour, OutlineColour, BackColour, Bold, Italic, Underline, StrikeOut, ScaleX, ScaleY, Spacing, Angle, BorderStyle, Outline, Shadow, Alignment, MarginL, MarginR, MarginV, Encoding\nStyle: Default,Arial,20,&H00FFFFFF,&H000000FF,&H00000000,&H00000000,0,0,0,0,100,100,0,0,1,1,0,2,10,10,10,1\n[Events]\nFormat: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text\nDialogue: 0,0:00:00.00,0:00:09.00,Default,,0,0,0,,{\\i1}Styled{\\i0}\n';
      final server = await serveGlitch((request) async {
        if (request.method == 'GET') {
          if (request.uri.path == '/subtitle.vtt') {
            subtitleHeader = request.headers.value('x-subtitle-fixture');
            request.response.statusCode = subtitleStatus;
            request.response.write(vtt);
          } else {
            request.response.statusCode = 404;
          }
        } else {
          calls++;
          final body =
              jsonDecode(await utf8.decoder.bind(request).join()) as Map;
          final system = (body['messages'] as List).first['content'] as String;
          expect(
            system,
            contains('Translation instructions:\n$expectedInstructions'),
          );
          expect(system, isNot(contains('manga only')));
          expect(system, isNot(contains('novel only')));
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
        }
        await request.response.close();
      });
      aiApiPresetKeyGlitch(aiApiCompatibleGlitch, '');
      aiApiSettingGlitch.file = () async => File('${root.path}/mock-ai.json');
      final setting = AiApiSettingGlitch(
        models: {aiApiCompatibleGlitch: 'mock'},
        mangaInstructions: 'manga only',
        novelInstructions: 'novel only',
        animeInstructions: expectedInstructions,
        compatibleUrl: 'http://127.0.0.1:${server.port}/v1/',
      );
      await aiApiSettingGlitch.save(setting);
      await aiApiSettingGlitch.reload();
      final player = Player(
        configuration: const PlayerConfiguration(
          vo: 'null',
          osc: false,
          libass: true,
        ),
      );
      final controller = subtitleTranslationPlayerGlitch(player)
        ..provider = aiApiCompatibleGlitch;
      final native = player.platform as NativePlayer;
      addTearDown(() async {
        await controller.close();
        await player.dispose();
      });
      await native.setProperty('vid', 'auto');
      await player.open(Media(video!), play: false);
      for (var i = 0; i < 100 && player.state.duration == Duration.zero; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      expect(player.state.duration, greaterThan(Duration.zero));
      await player.setVolume(0);
      final subtitle = File('${root.path}/local.srt');
      await subtitle.writeAsString(
        '1\n00:00:00,000 --> 00:00:09,000\nHello\n\n2\n00:00:10,000 --> 00:00:19,000\nLater\n\n3\n00:00:20,000 --> 00:00:30,000\nLast\n',
      );
      final original = SubtitleTrack.uri(subtitle.path, title: 'source');
      try {
        await setSubtitleTrackGlitch(player, original);
      } catch (_) {
        fail(
          'Source selection failed: sid=${await native.getProperty('sid')}, tracks=${await native.getProperty('track-list')}, path=${subtitle.path}',
        );
      }
      final originalId = await native.getProperty('sid');
      Future<void> waitFor(Future<bool> Function() predicate) async {
        for (var i = 0; i < 100; i++) {
          if (await predicate()) return;
          await Future<void>.delayed(const Duration(milliseconds: 50));
        }
        fail(
          'Playback condition timed out; error type: ${controller.error.runtimeType}; '
          'sid=${await native.getProperty('sid')}, position=${await native.getProperty('time-pos')}, '
          'text=${await native.getProperty('sub-text')}, tracks=${await native.getProperty('track-list')}',
        );
      }

      await player.seek(const Duration(seconds: 2));
      final cancelledStart = controller.setMode(
        SubtitleTranslationModeGlitch.translated,
      );
      await controller.stop();
      await cancelledStart;
      expect(controller.mode, SubtitleTranslationModeGlitch.off);
      expect(calls, 0);
      await player.play();
      await waitFor(
        () async => (await native.getProperty('sub-text')).contains('Hello'),
      );
      await controller.setMode(SubtitleTranslationModeGlitch.translated);
      await waitFor(
        () async =>
            (await native.getProperty('sub-text')).contains('translated Hello'),
      );
      final generated = (await native.getProperty('sid')).trim();
      expect(generated, isNot(originalId));
      expect(
        subtitleTracksGlitch(player)
            .canonical(SubtitleTrack(generated, null, null)),
        original,
      );
      final translatedCalls = calls;
      await controller.setMode(SubtitleTranslationModeGlitch.bilingual);
      await waitFor(
        () async =>
            (await native.getProperty('sub-text'))
                .contains('Hello\ntranslated Hello'),
      );
      expect(calls, translatedCalls);
      await native.setProperty('sub-delay', '2');
      await native.setProperty('sub-speed', '1.1');
      await player.setRate(1.5);
      await player.seek(const Duration(seconds: 25));
      await waitFor(
        () async =>
            (await native.getProperty('sub-text')).contains('translated Last'),
      );
      await player.seek(const Duration(seconds: 5));
      await waitFor(
        () async =>
            (await native.getProperty('sub-text')).contains('translated Hello'),
      );
      expect(calls, translatedCalls);
      await controller.stop();
      await waitFor(
        () async =>
            (await native.getProperty('sid')).trim() == originalId.trim(),
      );
      expect(await native.getProperty('sub-delay'), '2.000000');
      expect(
        double.parse(await native.getProperty('sub-speed')),
        closeTo(1.1, 0.001),
      );
      expect(
        double.parse(await native.getProperty('speed')),
        closeTo(1.5, 0.001),
      );
      final tracks = jsonDecode(await native.getProperty('track-list')) as List;
      expect(tracks.where((t) => t['title'] == 'AI'), isEmpty);
      expect(controller.mode, SubtitleTranslationModeGlitch.off);
      await player.pause();
      final beforeReopen = calls;
      await controller.setMode(SubtitleTranslationModeGlitch.translated);
      await waitFor(
        () async =>
            (await native.getProperty('sub-text')).contains('translated Hello'),
      );
      expect(calls, beforeReopen);
      expectedInstructions = 'changed anime only';
      await aiApiSettingGlitch.save(
        setting.copyWith(animeInstructions: expectedInstructions),
      );
      await aiApiSettingGlitch.reload();
      await controller.setMode(SubtitleTranslationModeGlitch.translated);
      await waitFor(
        () async =>
            calls > beforeReopen &&
            (await native.getProperty('sub-text')).contains('translated Hello'),
      );
      await controller.stop();
      await native.setProperty('sub-delay', '0');
      await native.setProperty('sub-speed', '1');
      await player.setRate(1);
      final styled = File('${root.path}/styled.ass');
      await styled.writeAsString(ass);
      for (final (track, text) in [
        (SubtitleTrack.uri(styled.path, title: 'ASS'), 'Styled'),
        (
          SubtitleTrack.uri(
            'http://127.0.0.1:${server.port}/subtitle.vtt',
            title: 'VTT',
          ),
          'Remote',
        ),
      ]) {
        if (text == 'Remote') {
          final registry = subtitleTracksGlitch(player)..reset();
          registry.configure([
            vid.Video(
              'low',
              '',
              '',
              headers: {'X-Subtitle-Fixture': 'present'},
              subtitles: [vid.Track(file: track.id, label: track.title)],
            ),
            vid.Video(
              'high',
              '',
              '',
              subtitles: [
                vid.Track(
                  file: track.id,
                  label: track.title,
                  headers: {'X-Subtitle-Fixture': 'wrong quality'},
                ),
              ],
            ),
          ], 'low');
          await native.setProperty(
            'http-header-fields',
            'X-Subtitle-Fixture: present',
          );
        }
        await setSubtitleTrackGlitch(player, track);
        final id = await native.getProperty('sid');
        await player.seek(const Duration(seconds: 2));
        await player.play();
        await waitFor(
          () async => (await native.getProperty('sub-text')).contains(text),
        );
        if (text == 'Remote') expect(subtitleHeader, 'present');
        await controller.setMode(
          SubtitleTranslationModeGlitch.translated,
          headers: {'X-Subtitle-Fixture': 'wrong fallback'},
        );
        await waitFor(
          () async =>
              (await native.getProperty('sub-text'))
                  .contains('translated $text'),
        );
        await controller.setMode(SubtitleTranslationModeGlitch.bilingual);
        await waitFor(
          () async =>
              (await native.getProperty('sub-text'))
                  .contains('$text\ntranslated $text'),
        );
        await controller.stop();
        expect(await native.getProperty('sid'), id);
        await player.pause();
      }
      expect(subtitleHeader, 'present');
      subtitleStatus = 403;
      final beforeLoadFailure = calls;
      final beforeLoadSid = await native.getProperty('sid');
      await controller.setMode(SubtitleTranslationModeGlitch.translated);
      expect(controller.mode, SubtitleTranslationModeGlitch.off);
      expect((controller.error as FormatException).message, 'subtitle_load');
      expect(calls, beforeLoadFailure);
      expect(await native.getProperty('sid'), beforeLoadSid);
      subtitleStatus = 200;
      await controller.setMode(SubtitleTranslationModeGlitch.translated);
      await controller.stop(restore: false);
      await player.open(Media(video), play: false);
      await waitFor(() async => player.state.duration > Duration.zero);
      expect(controller.mode, SubtitleTranslationModeGlitch.off);
      expect(
        (jsonDecode(await native.getProperty('track-list')) as List).where(
          (track) => track['title'] == 'AI',
        ),
        isEmpty,
      );
      await setSubtitleTrackGlitch(player, SubtitleTrack.no());
      final beforeUnavailable = calls;
      await controller.setMode(SubtitleTranslationModeGlitch.translated);
      expect(controller.mode, SubtitleTranslationModeGlitch.off);
      expect(controller.error, isA<FormatException>());
      expect(calls, beforeUnavailable);
      expect(await native.getProperty('sid'), 'no');
      await controller.stop();
      final utf16 = File('${root.path}/utf16.srt');
      await utf16.writeAsBytes([
        0xff,
        0xfe,
        for (final unit
            in '1\n00:00:00,000 --> 00:00:09,000\nEncoding fixture\n'
                .codeUnits) ...[unit & 255, unit >> 8],
      ]);
      await setSubtitleTrackGlitch(player, SubtitleTrack.uri(utf16.path));
      final utf16Sid = await native.getProperty('sid');
      final beforeEncodingFailure = calls;
      await controller.setMode(SubtitleTranslationModeGlitch.translated);
      expect(controller.mode, SubtitleTranslationModeGlitch.off);
      expect(controller.error, isA<FileSystemException>());
      expect(calls, beforeEncodingFailure);
      expect(await native.getProperty('sid'), utf16Sid);
    },
    skip: video == null || library == null
        ? 'Set GLITCH_SUBTITLE_VIDEO and GLITCH_LIBMPV in an isolated HOME'
        : false,
    timeout: const Timeout(Duration(minutes: 2)),
  );

  final embeddedVideo = Platform.environment['GLITCH_SUBTITLE_EMBEDDED_VIDEO'];
  for (final libass in [true, false]) {
    test(
      'embedded ASS and SRT use the selected stream over authenticated Range HTTP, libass=$libass',
      () async {
        HttpOverrides.global = null;
        final root = Directory(Platform.environment['HOME']!);
        expect(root.path, contains('glitch-translation-task_'));
        PathProviderPlatform.instance = _Paths(root.path);
        MediaKit.ensureInitialized(libmpv: library);
        final bytes = await File(embeddedVideo!).readAsBytes();
        var mediaRequests = 0, calls = 0;
        var reject = false;
        final sent = <String>[];
        final server = await serveGlitch((request) async {
          if (request.uri.path == '/stream') {
            mediaRequests++;
            expect(request.headers.value('user-agent'), 'subtitle-fixture');
            expect(
              request.headers.value('referer'),
              'https://fixture.invalid/',
            );
            final range = RegExp(r'bytes=(\d+)-(\d*)')
                .firstMatch(request.headers.value('range') ?? '');
            expect(range, isNotNull);
            final first = int.parse(range![1]!);
            final last = range[2]!.isEmpty
                ? bytes.length - 1
                : int.parse(range[2]!).clamp(first, bytes.length - 1);
            request.response.statusCode = 206;
            request.response.headers.set('Content-Type', 'video/x-matroska');
            request.response.headers.set('Accept-Ranges', 'bytes');
            request.response.headers.set(
              'Content-Range',
              'bytes $first-$last/${bytes.length}',
            );
            request.response.contentLength = last - first + 1;
            request.response.add(bytes.sublist(first, last + 1));
          } else if (request.method == 'POST') {
            calls++;
            final body =
                jsonDecode(await utf8.decoder.bind(request).join()) as Map;
            expect(request.uri.path, '/v1/chat/completions');
            expect(body['model'], 'mock');
            final messages = body['messages'] as List;
            expect(messages.first['content'], contains('Korean'));
            expect(messages.first['content'], contains('anime embedded only'));
            expect(messages.first['content'], isNot(contains('manga only')));
            expect(messages.first['content'], isNot(contains('novel only')));
            final segments =
                (jsonDecode(messages.last['content'] as String)
                        as Map)['segments']
                    as List;
            sent.addAll(segments.map((s) => s['text'] as String));
            if (reject) {
              request.response.statusCode = 400;
            } else {
              request.response.write(
                jsonEncode({
                  'choices': [
                    {
                      'finish_reason': 'stop',
                      'message': {
                        'content': jsonEncode({
                          'segments': [
                            for (final s in segments)
                              {'id': s['id'], 'text': '번역 ${s['text']}'},
                          ],
                        }),
                      },
                    },
                  ],
                }),
              );
            }
          } else {
            request.response.statusCode = 404;
          }
          await request.response.close();
        });
        aiApiPresetKeyGlitch(aiApiCompatibleGlitch, 'fixture');
        aiApiSettingGlitch.file = () async =>
            File('${root.path}/embedded-ai.json');
        await aiApiSettingGlitch.save(
          AiApiSettingGlitch(
            models: {aiApiCompatibleGlitch: 'mock'},
            mangaInstructions: 'manga only',
            novelInstructions: 'novel only',
            animeInstructions: 'anime embedded only',
            compatibleUrl: 'http://127.0.0.1:${server.port}/v1/',
          ),
        );
        await aiApiSettingGlitch.reload();
        final player = Player(
          configuration: PlayerConfiguration(
            vo: 'null',
            osc: false,
            libass: libass,
          ),
        );
        final native = player.platform as NativePlayer;
        final controller = subtitleTranslationPlayerGlitch(player)
          ..provider = aiApiCompatibleGlitch;
        addTearDown(() async {
          await controller.close();
          await player.dispose();
        });
        Future<void> waitFor(Future<bool> Function() predicate) async {
          for (var i = 0; i < 120; i++) {
            if (await predicate()) return;
            await Future<void>.delayed(const Duration(milliseconds: 50));
          }
          fail(
            'Embedded condition timed out: error=${controller.error}, calls=$calls, texts=$sent, sid=${await native.getProperty('sid')}, secondary=${await native.getProperty('secondary-sid')}, text=${await native.getProperty('secondary-sub-text')}, visibility=${await native.getProperty('sub-visibility')}, position=${player.state.position}, lines=${await native.getProperty('sub-lines')}',
          );
        }

        await native.setProperty('vid', 'auto');
        await player.open(
          Media(
            'http://127.0.0.1:${server.port}/stream',
            httpHeaders: {
              'User-Agent': 'subtitle-fixture',
              'Referer': 'https://fixture.invalid/',
            },
          ),
          play: false,
        );
        await waitFor(() async => player.state.duration > Duration.zero);
        await player.setVolume(0);
        final tracks = (jsonDecode(
          await native.getProperty('track-list'),
        ) as List).where((t) => t['type'] == 'sub').toList();
        expect(tracks.first['lang'], 'ara');
        expect(tracks[3]['title'], 'English Full');
        expect(tracks[4]['title'], 'English Forced');
        for (final title in ['English Full', 'English SRT']) {
          final track = tracks.singleWhere((t) => t['title'] == title);
          final id = '${track['id']}';
          await setSubtitleTrackGlitch(player, SubtitleTrack(id, title, 'eng'));
          await player.seek(const Duration(seconds: 2));
          await player.play();
          await waitFor(
            () async =>
                (await native.getProperty('sub-text'))
                    .contains('English dialogue'),
          );
          final requestsBeforeTranslation = mediaRequests;
          await controller.setMode(
            SubtitleTranslationModeGlitch.translated,
            mediaIdentity: title,
          );
          expect(controller.mode, SubtitleTranslationModeGlitch.translated);
          await waitFor(
            () async =>
                (await native.getProperty('secondary-sub-text'))
                    .contains('번역 English dialogue'),
          );
          await waitFor(
            () async => (await native.getProperty('sub-visibility')) == 'no',
          );
          expect(
            controller.displayLines([
              await native.getProperty('sub-text'),
              await native.getProperty('secondary-sub-text'),
            ]),
            ['번역 English dialogue'],
          );
          expect(await native.getProperty('sid'), id);
          expect(mediaRequests, requestsBeforeTranslation);
          expect(
            sent.every((s) => !s.contains('Arabic') && !s.contains('Forced')),
            true,
          );
          final translatedCalls = calls;
          await controller.setMode(SubtitleTranslationModeGlitch.bilingual);
          await waitFor(
            () async =>
                (await native.getProperty('sub-visibility')) ==
                (libass ? 'yes' : 'no'),
          );
          expect(
            await native.getProperty('sub-text'),
            contains('English dialogue'),
          );
          expect(
            await native.getProperty('secondary-sub-text'),
            contains('번역 English dialogue'),
          );
          expect(
            controller.displayLines([
              'English dialogue',
              '번역 English dialogue',
            ]),
            ['English dialogue', '번역 English dialogue'],
          );
          expect(calls, translatedCalls);
          await native.setProperty('sub-delay', '2');
          await native.setProperty('sub-speed', '1.1');
          await player.setRate(1.5);
          await player.seek(const Duration(seconds: 25));
          await waitFor(
            () async =>
                (await native.getProperty('secondary-sub-text'))
                    .contains('번역 English last'),
          );
          await player.seek(const Duration(seconds: 5));
          await waitFor(
            () async =>
                (await native.getProperty('secondary-sub-text'))
                    .contains('번역 English dialogue'),
          );
          await controller.stop();
          expect(await native.getProperty('sid'), id);
          expect(await native.getProperty('secondary-sid'), 'no');
          expect(
            await native.getProperty('sub-visibility'),
            libass ? 'yes' : 'no',
          );
          expect(await native.getProperty('sub-delay'), '2.000000');
          await player.pause();
          await native.setProperty('sub-delay', '0');
          await native.setProperty('sub-speed', '1');
          await player.setRate(1);
        }
        reject = true;
        await player.seek(const Duration(seconds: 2));
        await player.play();
        await controller.setMode(
          SubtitleTranslationModeGlitch.translated,
          mediaIdentity: 'failure',
        );
        await waitFor(() async => controller.error != null);
        expect(controller.mode, SubtitleTranslationModeGlitch.translated);
        expect(
          await native.getProperty('sub-visibility'),
          libass ? 'yes' : 'no',
        );
        expect(
          await native.getProperty('sub-text'),
          contains('English dialogue'),
        );
        final failedCalls = calls;
        await Future<void>.delayed(const Duration(milliseconds: 250));
        expect(calls, failedCalls);
        reject = false;
        controller.retry();
        await waitFor(
          () async =>
              (await native.getProperty('secondary-sub-text'))
                  .contains('번역 English dialogue'),
        );
        await controller.stop();
        expect(controller.error, null);
        final bitmap = tracks.singleWhere(
          (track) => track['codec'] == 'hdmv_pgs_subtitle',
        );
        await setSubtitleTrackGlitch(
          player,
          SubtitleTrack('${bitmap['id']}', 'Bitmap', null),
        );
        final bitmapCalls = calls;
        final bitmapSid = await native.getProperty('sid');
        await controller.setMode(SubtitleTranslationModeGlitch.translated);
        expect(controller.mode, SubtitleTranslationModeGlitch.off);
        expect(
          (controller.error as FormatException).message,
          bitmapSid == 'no'
              ? 'subtitle_track_unselected'
              : 'subtitle_text_unavailable',
        );
        expect(await native.getProperty('sid'), bitmapSid);
        expect(calls, bitmapCalls);
        await controller.stop();
        await setSubtitleTrackGlitch(player, SubtitleTrack.no());
        final noTrackCalls = calls;
        await controller.setMode(SubtitleTranslationModeGlitch.translated);
        expect(controller.mode, SubtitleTranslationModeGlitch.off);
        expect(
          (controller.error as FormatException).message,
          'subtitle_track_unselected',
        );
        expect(calls, noTrackCalls);
        await controller.stop();
        expect(controller.error, null);
      },
      skip: embeddedVideo == null || library == null,
      timeout: const Timeout(Duration(minutes: 2)),
    );
  }
}
