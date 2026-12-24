import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/glitch/services/cast/assistant_relay_glitch.dart';
import 'package:mangayomi/glitch/services/upscale/remote_upscale_glitch.dart';

import '../upscale/fake_assistant_token_glitch.dart';

String loopback(String origin) =>
    'http://127.0.0.1:4321/tok/playlist.m3u8?url='
    '${base64UrlEncode(utf8.encode(origin)).replaceAll('=', '')}';

void main() {
  late Directory directory;
  final posts = <Map<String, Object?>>[];
  var healthCalls = 0;
  dynamic healthAnswer;
  dynamic postAnswer;

  setUp(() async {
    fakeAssistantTokenGlitch();
    directory = await Directory.systemTemp.createTemp('cast-assistant-');
    CastAssistantGlitch.store.file = () async =>
        File('${directory.path}/glitch_cast_assistant')
          ..writeAsStringSync('true');
    await CastAssistantGlitch.store.reload();
    RemoteUpscaleConfigStoreGlitch.fileProvider = () async =>
        File('${directory.path}/assistant.json')..writeAsStringSync(
          jsonEncode({
            ...const RemoteUpscaleConfigGlitch(
              enabled: true,
              url: 'http://assistant:8787',
            ).toJson(),
            'token': 'secret',
          }),
        );
    RemoteUpscaleConfigStoreGlitch.reset();
    CastAssistantGlitch.reset();
    posts.clear();
    healthCalls = 0;
    healthAnswer = {
      'cast_relay': {'public_url': 'http://100.1.2.3:8788'},
    };
    postAnswer = {
      'id': 'session1',
      'url': 'http://100.1.2.3:8788/c/session1/playlist.m3u8?url=x',
      'type': 'application/vnd.apple.mpegurl',
      'expires_at': 1,
    };
    CastAssistantGlitch.health = (_) async {
      healthCalls++;
      return healthAnswer;
    };
    CastAssistantGlitch.post = (url, token, path, body) async {
      expect(url, 'http://assistant:8787');
      expect(token, 'secret');
      expect(path, 'v1/cast/session');
      posts.add(body);
      if (postAnswer is Exception) throw postAnswer as Exception;
      return postAnswer;
    };
  });

  tearDown(() async {
    RemoteUpscaleConfigStoreGlitch.reset();
    CastAssistantGlitch.reset();
    CastAssistantGlitch.store.current = false;
    await directory.delete(recursive: true);
  });

  test('restores the origin behind the loopback HLS proxy only', () {
    const origin = 'https://cdn.example/ep1/master.m3u8?x=1';
    expect(castOriginGlitch(Uri.parse(loopback(origin))), Uri.parse(origin));
    expect(castOriginGlitch(Uri.parse(origin)), Uri.parse(origin));
    expect(castOriginGlitch(Uri.parse('http://127.0.0.1:5/video.mp4')), null);
    expect(
      castOriginGlitch(Uri.parse('http://localhost:5/p.m3u8?url=%%%')),
      null,
    );
    expect(castOriginGlitch(Uri.parse('file:///tmp/a.mp4')), null);
    expect(castOriginGlitch(null), null);
  });

  test(
    'registers the origin with stripped headers and memoizes health',
    () async {
      final source = Uri.parse(loopback('https://cdn.example/ep1/master.m3u8'));
      final headers = {
        'Referer': 'https://site.example/',
        'X-Hls-Key': '00112233445566778899aabbccddeeff',
        'x-glitch-exit': 'home',
      };
      final session = await CastAssistantGlitch.session(source, headers, '1화');
      expect(session?.id, 'session1');
      expect(session?.url.host, '100.1.2.3');
      expect(session?.type, 'application/vnd.apple.mpegurl');
      expect(posts.single, {
        'url': 'https://cdn.example/ep1/master.m3u8',
        'headers': {
          'Referer': 'https://site.example/',
          'X-Hls-Key': '00112233445566778899aabbccddeeff',
        },
        'title': '1화',
      });
      await CastAssistantGlitch.session(source, headers, '1화');
      expect(healthCalls, 1);
      expect(posts, hasLength(2));
    },
  );

  test('falls back when any delegation condition fails', () async {
    final source = Uri.parse('https://cdn.example/ep1.mp4');
    Future<void> expectNone({bool posted = false}) async {
      expect(await CastAssistantGlitch.session(source, const {}, 't'), null);
      expect(posts, posted ? isNotEmpty : isEmpty);
      posts.clear();
    }

    CastAssistantGlitch.store.current = false;
    await expectNone();
    CastAssistantGlitch.store.current = true;

    healthAnswer = {'ok': true};
    await expectNone();
    expect(healthCalls, 1);
    CastAssistantGlitch.reset();
    healthAnswer = Exception('down');
    CastAssistantGlitch.health = (_) async => throw healthAnswer as Exception;
    await expectNone();
    CastAssistantGlitch.reset();
    CastAssistantGlitch.health = (_) async {
      healthCalls++;
      return {
        'cast_relay': {'public_url': 'x'},
      };
    };

    expect(
      await CastAssistantGlitch.session(
        Uri.parse('https://cdn.example/ep1/manifest.mpd'),
        const {},
        't',
      ),
      null,
    );
    expect(posts, isEmpty);

    postAnswer = const HttpException('cast_fetch_failed');
    await expectNone(posted: true);
    postAnswer = {
      'id': 's',
      'url': 'http://100.1.2.3/c/s/media?url=x',
      'type': 'application/dash+xml',
    };
    await expectNone(posted: true);
    postAnswer = {'id': 's', 'url': 'not a url', 'type': 'video/mp4'};
    await expectNone(posted: true);

    RemoteUpscaleConfigStoreGlitch.fileProvider = () async =>
        File('${directory.path}/off.json')..writeAsStringSync(
          jsonEncode(const RemoteUpscaleConfigGlitch(enabled: true).toJson()),
        );
    RemoteUpscaleConfigStoreGlitch.reset();
    postAnswer = {
      'id': 's',
      'url': 'http://100.1.2.3/c/s/media?url=x',
      'type': 'video/mp4',
    };
    expect((await CastAssistantGlitch.session(source, const {}, 't'))?.id, 's');
    expect(posts, hasLength(1));
    posts.clear();
    fakeAssistantTokenGlitch();
    RemoteUpscaleConfigStoreGlitch.reset();
    await expectNone();
  });

  test('delegates without the remote upscale mode and retries a failed health soon', () async {
    RemoteUpscaleConfigStoreGlitch.fileProvider = () async =>
        File('${directory.path}/upscale-off.json')..writeAsStringSync(
          jsonEncode({
            ...const RemoteUpscaleConfigGlitch(
              enabled: false,
              url: 'http://assistant:8787',
            ).toJson(),
            'token': 'secret',
          }),
        );
    RemoteUpscaleConfigStoreGlitch.reset();
    healthAnswer = {'ok': true};
    final source = Uri.parse('https://cdn.example/ep1.mp4');
    expect(await CastAssistantGlitch.session(source, const {}, 't'), null);
    expect(await CastAssistantGlitch.session(source, const {}, 't'), null);
    expect(healthCalls, 1);
    healthAnswer = {
      'cast_relay': {'public_url': 'x'},
    };
    CastAssistantGlitch.reset();
    expect(
      (await CastAssistantGlitch.session(source, const {}, 't'))?.id,
      'session1',
    );
    expect(posts, hasLength(1));
  });
}
