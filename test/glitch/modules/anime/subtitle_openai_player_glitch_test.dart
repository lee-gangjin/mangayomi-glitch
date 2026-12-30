import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:mangayomi/glitch/modules/anime/subtitle_translation_player_glitch.dart';
import 'package:mangayomi/glitch/modules/anime/utils/subtitle_tracks_glitch.dart';
import 'package:mangayomi/glitch/services/translate/ai_api_diagnostic_glitch.dart';
import 'package:mangayomi/glitch/services/translate/ai_api_glitch.dart';
import 'package:mangayomi/glitch/services/translate/subtitle_document_glitch.dart';
import 'package:mangayomi/glitch/services/wireguard/exit_route_glitch.dart';
import 'package:mangayomi/models/video.dart' as vid;
import 'package:mangayomi/services/crash_report.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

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
  final video = Platform.environment['GLITCH_SUBTITLE_VIDEO'];
  final library = Platform.environment['GLITCH_LIBMPV'];
  setUpAll(isolatePlayerHarnessGlitch);
  test(
    'OpenAI external ASS keeps the selected track through modes and retries',
    () async {
      HttpOverrides.global = null;
      final root = Directory(Platform.environment['HOME']!);
      expect(root.path, contains('glitch-translation-task_'));
      final state = await root.createTemp('openai-player-');
      addTearDown(() => state.delete(recursive: true));
      final paths = PathProviderPlatform.instance;
      PathProviderPlatform.instance = _Paths(state.path);
      addTearDown(() => PathProviderPlatform.instance = paths);
      final log = aiApiLogGlitch;
      aiApiLogGlitch = (_) {};
      addTearDown(() => aiApiLogGlitch = log);
      MediaKit.ensureInitialized(libmpv: library);
      final assPath = Platform.environment['GLITCH_SUBTITLE_ASS'];
      final ass = assPath == null
          ? '[Script Info]\nScriptType: v4.00+\nPlayResX: 160\nPlayResY: 90\n'
                '[V4+ Styles]\nFormat: Name, Fontname, Fontsize, PrimaryColour, SecondaryColour, OutlineColour, BackColour, Bold, Italic, Underline, StrikeOut, ScaleX, ScaleY, Spacing, Angle, BorderStyle, Outline, Shadow, Alignment, MarginL, MarginR, MarginV, Encoding\n'
                'Style: Default,Arial,20,&H00FFFFFF,&H000000FF,&H00000000,&H00000000,0,0,0,0,100,100,0,0,1,1,0,2,10,10,10,1\n'
                '[Events]\nFormat: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text\n'
                'Dialogue: 0,0:00:01.00,0:00:09.00,Default,,0,0,0,,{\\i1}Fixture dialogue{\\i0}\n'
                'Dialogue: 0,0:00:04.00,0:00:04.00,Default,,0,0,0,,Invisible fixture\n'
                'Dialogue: 0,0:00:10.00,0:00:19.00,Default,,0,0,0,,Fixture later\n'
          : await File(assPath).readAsString();
      final document = SubtitleDocumentGlitch.parse(ass);
      final cue = document.cues.firstWhere((cue) => cue.segments.isNotEmpty);
      final position = int.tryParse(
        Platform.environment['GLITCH_SUBTITLE_SECOND'] ?? '',
      );
      final sourceSegments = document.cues
          .expand((cue) => cue.segments)
          .toSet();
      var calls = 0, reads = 0;
      var failure = '';
      var subtitleStatus = 200;
      var subtitleBody = ass;
      final server = await serveGlitch((request) async {
        if (request.method == 'GET') {
          reads++;
          expect(request.headers.value('referer'), 'https://fixture.invalid/');
          request.response.statusCode = subtitleStatus;
          request.response.write(subtitleBody);
        } else {
          calls++;
          expect(request.uri.path, '/v1/responses');
          expect(request.headers.value('authorization'), 'Bearer fixture-only');
          final body =
              jsonDecode(await utf8.decoder.bind(request).join()) as Map;
          expect(body['model'], 'mock');
          expect(body['store'], false);
          expect(body['max_output_tokens'], aiApiDefaultOutputTokensGlitch);
          final input = body['input'] as List;
          expect(input.first['content'], contains('auto to Korean'));
          expect(input.first['content'], contains('video subtitles'));
          final segments =
              (jsonDecode(input.last['content'] as String) as Map)['segments']
                  as List;
          expect(segments, isNotEmpty);
          expect(
            segments.every((s) => sourceSegments.contains(s['text'])),
            true,
          );
          final translated = [
            for (final s in segments) {'id': s['id'], 'text': '번역 문장'},
          ];
          if (failure == 'http') request.response.statusCode = 400;
          request.response.headers.contentType = ContentType.json;
          request.response.write(
            jsonEncode({
              'status': failure == 'incomplete' ? 'incomplete' : 'completed',
              if (failure == 'incomplete')
                'incomplete_details': {'reason': 'max_output_tokens'},
              'output': [
                {
                  'type': 'message',
                  'content': [
                    {
                      'type': 'output_text',
                      'text': failure == 'malformed'
                          ? '{'
                          : jsonEncode({
                              'segments': failure == 'missing_id'
                                  ? []
                                  : translated,
                            }),
                    },
                  ],
                },
              ],
            }),
          );
        }
        await request.response.close();
      });
      final endpoint = aiApiEndpointsGlitch['openai'];
      final lookup = ExitRouteGlitch.lookup;
      ExitRouteGlitch.lookup = (name) =>
          name == 'node:fixture' ? server.port : null;
      addTearDown(() => ExitRouteGlitch.lookup = lookup);
      aiApiEndpointsGlitch['openai'] = Uri.parse(
        'http://127.0.0.1:${server.port}/v1/',
      );
      addTearDown(() => aiApiEndpointsGlitch['openai'] = endpoint!);
      aiApiPresetKeyGlitch('openai', 'fixture-only');
      aiApiSettingGlitch.file = () async =>
          File('${state.path}/openai-fixture.json');
      await aiApiSettingGlitch.save(
        const AiApiSettingGlitch(models: {'openai': 'mock'}),
      );
      await aiApiSettingGlitch.reload();
      final player = Player(
        configuration: const PlayerConfiguration(
          vo: 'null',
          osc: false,
          libass: true,
        ),
      );
      final native = player.platform as NativePlayer;
      final controller = subtitleTranslationPlayerGlitch(player);
      final registry = subtitleTracksGlitch(player);
      addTearDown(() async {
        await controller.close();
        registry.reset();
        await player.dispose();
      });
      Future<void> waitFor(Future<bool> Function() condition) async {
        for (var i = 0; i < 120; i++) {
          if (await condition()) return;
          await Future<void>.delayed(const Duration(milliseconds: 50));
        }
        fail('Subtitle condition timed out: ${controller.error.runtimeType}');
      }

      await native.setProperty('ao', 'null');
      await native.setProperty('vid', 'auto');
      await player.open(Media(video!), play: false);
      await waitFor(() async => player.state.duration > Duration.zero);
      for (final managed in [true, false]) {
        registry.reset();
        final address = managed
            ? 'http://subtitle.example/$managed.ass'
            : 'http://127.0.0.1:${server.port}/$managed.ass';
        const headers = {'Referer': 'https://fixture.invalid/'};
        const label = 'Language (enm) (English [Honorific] [MTBB])';
        registry.configure([
          vid.Video(
            'fixture',
            '',
            '',
            headers: managed
                ? ExitRouteGlitch.stamp(headers, 'node:fixture')
                : headers,
            subtitles: [
              vid.Track(
                file: address,
                label: label,
                headers: managed ? headers : null,
              ),
            ],
          ),
        ], 'fixture');
        await native.setProperty(
          'http-header-fields',
          'Referer: https://fixture.invalid/',
        );
        final original = SubtitleTrack.uri(
          address,
          title: label,
          language: 'enm',
        );
        await setSubtitleTrackGlitch(player, original);
        final sid = await native.getProperty('sid');
        expect(registry.canonical(SubtitleTrack(sid, null, null)), original);
        await player.seek(
          position == null
              ? cue.start + const Duration(milliseconds: 100)
              : Duration(seconds: position),
        );
        await player.play();
        await waitFor(
          () async => (await native.getProperty('sub-text')).isNotEmpty,
        );
        await player.pause();
        final sourceText = await native.getProperty('sub-text');
        final readsBefore = reads;
        for (final scenario in [
          '',
          'http',
          'malformed',
          'missing_id',
          'incomplete',
        ]) {
          failure = scenario;
          final before = calls;
          await setSubtitleTrackGlitch(
            player,
            SubtitleTrack.data(
              '1\n00:00:00,000 --> 01:00:00,000\nDecoy track\n',
              title: 'Decoy',
            ),
          );
          await setSubtitleTrackGlitch(player, original);
          await controller.setMode(
            SubtitleTranslationModeGlitch.translated,
            mediaIdentity: '$managed/$scenario',
          );
          if (scenario.isNotEmpty) {
            await waitFor(() async => controller.error != null);
            expect(controller.mode, SubtitleTranslationModeGlitch.translated);
            expect(await native.getProperty('sub-text') == sourceText, true);
            expect(await native.getProperty('sid'), sid);
            final failed = calls;
            await controller.refreshClock();
            await Future<void>.delayed(const Duration(milliseconds: 150));
            expect(calls, failed);
            failure = '';
            controller.retry();
          }
          await waitFor(
            () async =>
                (await native.getProperty('sub-text')).contains('번역 문장'),
          );
          expect(calls, greaterThan(before));
          expect(controller.error, null);
          expect(
            registry.canonical(
              SubtitleTrack(await native.getProperty('sid'), null, null),
            ),
            original,
          );
          final translatedCalls = calls;
          await controller.setMode(SubtitleTranslationModeGlitch.bilingual);
          await waitFor(() async {
            final text = await native.getProperty('sub-text');
            return text.contains(sourceText) && text.contains('번역 문장');
          });
          expect(calls, translatedCalls);
          await controller.stop();
          expect(await native.getProperty('sid'), sid);
          expect(await native.getProperty('sub-text') == sourceText, true);
          expect(controller.mode, SubtitleTranslationModeGlitch.off);
        }
        if (managed) expect(reads, readsBefore);
        if (!managed) {
          subtitleStatus = 403;
          final before = calls;
          await controller.setMode(SubtitleTranslationModeGlitch.translated);
          expect(controller.mode, SubtitleTranslationModeGlitch.off);
          expect(
            (controller.error as FormatException).message,
            'subtitle_load',
          );
          expect(calls, before);
          expect(await native.getProperty('sid'), sid);
          subtitleStatus = 200;
          await controller.setMode(
            SubtitleTranslationModeGlitch.translated,
            mediaIdentity: 'read-retry',
          );
          await waitFor(
            () async =>
                (await native.getProperty('sub-text')).contains('번역 문장'),
          );
          await controller.stop();
          subtitleBody =
              '[Events]\nFormat: Start, End, Text\n'
              'Dialogue: 0:00:02.00,0:00:01.00,Invalid timing';
          final beforeParse = calls;
          await controller.setMode(SubtitleTranslationModeGlitch.translated);
          expect(controller.mode, SubtitleTranslationModeGlitch.off);
          expect(
            (controller.error as FormatException).message,
            'subtitle_time',
          );
          expect(calls, beforeParse);
          expect(jsonDecode(CrashReports.latest!.error), {
            'stage': 'parse',
            'code': 'subtitle_time',
          });
          subtitleBody = ass;
          aiApiPresetKeyGlitch(null);
          await controller.setMode(SubtitleTranslationModeGlitch.translated);
          expect(controller.mode, SubtitleTranslationModeGlitch.off);
          expect(calls, beforeParse);
          expect(jsonDecode(CrashReports.latest!.error), {
            'stage': 'credentials',
            'code': 'platform',
          });
          aiApiPresetKeyGlitch('openai', 'fixture-only');
          await controller.setMode(
            SubtitleTranslationModeGlitch.translated,
            mediaIdentity: 'credentials-retry',
          );
          await waitFor(
            () async =>
                (await native.getProperty('sub-text')).contains('번역 문장'),
          );
          await controller.stop();
        }
      }
    },
    skip: video == null || library == null,
    timeout: const Timeout(Duration(minutes: 2)),
  );
}
