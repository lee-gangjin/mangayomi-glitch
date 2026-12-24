import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_chrome_cast/flutter_chrome_cast.dart' as cast;
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/glitch/services/cast/assistant_relay_glitch.dart';
import 'package:mangayomi/glitch/services/cast/cast_foreground_glitch.dart';
import 'package:mangayomi/glitch/services/cast/controller_glitch.dart';
import 'package:mangayomi/glitch/services/cast/transport_glitch.dart';
import 'package:mangayomi/glitch/services/upscale/remote_upscale_glitch.dart';
import 'package:wakelock_plus_platform_interface/messages.g.dart';

import '../upscale/fake_assistant_token_glitch.dart';

class _Transport extends CastTransportGlitch {
  bool online = true;
  final sessions = StreamController<void>.broadcast();
  final statuses = StreamController<cast.GoggleCastMediaStatus?>.broadcast();
  cast.GoggleCastMediaStatus? status;
  Duration current = Duration.zero;
  final loads = <cast.GoogleCastMediaInformation>[];

  @override
  bool get connected => online;
  @override
  Stream<void> get sessionChanges => sessions.stream;
  @override
  Stream<List<cast.GoogleCastDevice>> get devicesStream => const Stream.empty();
  @override
  Stream<String> get messages => const Stream.empty();
  @override
  cast.GoggleCastMediaStatus? get mediaStatus => status;
  @override
  Stream<cast.GoggleCastMediaStatus?> get mediaStatuses => statuses.stream;
  @override
  Stream<Duration> get positions => const Stream.empty();
  @override
  Duration get position => current;
  @override
  InternetAddress? get localAddress => InternetAddress.loopbackIPv4;
  @override
  Future<void> initialize() async {}
  @override
  Future<void> loadMedia(
    cast.GoogleCastMediaInformation media,
    Duration position,
  ) async {
    loads.add(media);
    current = position;
    emit(playing(media.contentId, media.contentUrl));
  }

  void emit(cast.GoggleCastMediaStatus? value) => statuses.add(status = value);
  @override
  Future<void> stop() async {}
  @override
  Future<void> disconnect() async {}
  @override
  Future<void> dispose() async {
    await sessions.close();
    await statuses.close();
  }
}

cast.GoggleCastMediaStatus playing(
  String id,
  Uri? url, {
  cast.CastMediaPlayerState state = cast.CastMediaPlayerState.playing,
}) => cast.GoggleCastMediaStatus(
  mediaSessionID: 1,
  playerState: state,
  playbackRate: 1,
  volume: 1,
  isMuted: false,
  repeatMode: cast.GoogleCastMediaRepeatMode.off,
  mediaInformation: cast.GoogleCastMediaInformation(
    contentId: id,
    contentUrl: url,
    streamType: cast.CastMediaStreamType.buffered,
    contentType: 'application/vnd.apple.mpegurl',
    duration: const Duration(minutes: 24),
  ),
);

const origin = 'https://cdn.example/ep1/master.m3u8';
final proxied =
    'http://127.0.0.1:4321/tok/playlist.m3u8?url='
    '${base64UrlEncode(utf8.encode(origin)).replaceAll('=', '')}';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  late _Transport transport;
  late CastControllerGlitch controller;
  final posts = <Map<String, Object?>>[];
  final activity = <String>[];
  Object? postFailure;

  setUp(() async {
    fakeAssistantTokenGlitch();
    activity.clear();
    CastForegroundGlitch.activity = (method, [arguments]) async =>
        activity.add('$method ${arguments?['route'] ?? ''}');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockDecodedMessageHandler(
      const BasicMessageChannel<Object?>(
        'dev.flutter.pigeon.wakelock_plus_platform_interface.WakelockPlusApi.isEnabled',
        WakelockPlusApi.pigeonChannelCodec,
      ),
      (_) async => [IsEnabledMessage(enabled: false)],
    );
    messenger.setMockDecodedMessageHandler(
      const BasicMessageChannel<Object?>(
        'dev.flutter.pigeon.wakelock_plus_platform_interface.WakelockPlusApi.toggle',
        WakelockPlusApi.pigeonChannelCodec,
      ),
      (_) async => [null],
    );
    directory = await Directory.systemTemp.createTemp('cast-controller-');
    CastAssistantGlitch.store.file = () async =>
        File('${directory.path}/glitch_cast_assistant')
          ..writeAsStringSync('true');
    CastAssistantGlitch.store.current = true;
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
    CastAssistantGlitch.health = (_) async => {
      'cast_relay': {'public_url': 'http://100.1.2.3:8788'},
    };
    posts.clear();
    postFailure = null;
    CastAssistantGlitch.post = (url, token, path, body) async {
      posts.add(body);
      if (postFailure != null) throw postFailure!;
      return {
        'id': 'session${posts.length}',
        'url':
            'http://100.1.2.3:8788/c/session${posts.length}/playlist.m3u8?url=x',
        'type': 'application/vnd.apple.mpegurl',
      };
    };
    transport = _Transport();
    controller = CastControllerGlitch(transport: transport);
    await controller.initialize();
  });

  tearDown(() async {
    controller.dispose();
    RemoteUpscaleConfigStoreGlitch.reset();
    CastAssistantGlitch.reset();
    CastAssistantGlitch.store.current = false;
    await directory.delete(recursive: true);
  });

  final progress = <Duration>[];
  var started = 0;
  CastContentGlitch episode({String video = '', String owner = 'one'}) =>
      CastContentGlitch.video(
        owner: owner,
        title: 'Episode 1',
        video: video.isEmpty ? proxied : video,
        headers: const {
          'Referer': 'https://site.example/',
          'x-glitch-exit': 'e',
        },
        position: const Duration(minutes: 5),
        onStarted: () async => started++,
        onProgress: (position, _) => progress.add(position),
        onStopped: (_) async {},
      );

  Future<void> loseSession() async {
    transport.online = false;
    transport.sessions.add(null);
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);
    expect(controller.content, null);
    transport.online = true;
  }

  test(
    'delegated video is cast from the assistant and reattached on return',
    () async {
      progress.clear();
      started = 0;
      await controller.load(episode());
      expect(transport.loads.single.contentUrl?.host, '100.1.2.3');
      expect(
        transport.loads.single.contentType,
        'application/vnd.apple.mpegurl',
      );
      expect(posts.single['url'], origin);
      expect(posts.single['headers'], {'Referer': 'https://site.example/'});
      expect(started, 1);
      expect(controller.videoRoute, 'assistant');
      final id = transport.loads.single.contentId;

      await loseSession();
      expect(controller.videoRoute, null);
      expect(activity, ['end ', 'start Assistant relay']);
      transport.current = const Duration(minutes: 20);
      await controller.load(episode());
      expect(transport.loads, hasLength(1));
      expect(controller.videoRoute, 'assistant');
      expect(controller.loaded, true);
      expect(controller.playing, true);
      expect(controller.position, const Duration(minutes: 20));
      expect(controller.duration, const Duration(minutes: 24));
      expect(progress.last, const Duration(minutes: 20));
      expect(started, 1);
      expect(posts, hasLength(1));

      await loseSession();
      transport.status = null;
      Timer(
        const Duration(milliseconds: 300),
        () => transport.emit(
          playing(id, null, state: cast.CastMediaPlayerState.paused),
        ),
      );
      await controller.load(episode());
      expect(transport.loads, hasLength(1));
      expect(controller.playing, false);

      await loseSession();
      transport.emit(playing(id, null));
      await controller.load(episode(video: 'https://cdn.example/ep2.mp4'));
      expect(transport.loads, hasLength(2));
      expect(posts, hasLength(2));

      await loseSession();
      transport.status = null;
      await controller.load(episode(video: 'https://cdn.example/ep2.mp4'));
      expect(transport.loads, hasLength(3));

      activity.clear();
      controller.stopOwner('one');
      await Future<void>.delayed(Duration.zero);
      expect(activity, ['end ']);
      transport.emit(playing(transport.loads.last.contentId, null));
      await controller.load(episode(video: 'https://cdn.example/ep2.mp4'));
      expect(transport.loads, hasLength(4));
    },
  );

  test(
    'registration failure and the switch fall back to the phone relay',
    () async {
      postFailure = const HttpException('cast_fetch_failed');
      await controller.load(episode());
      expect(posts, hasLength(1));
      expect(transport.loads.single.contentUrl?.host, '127.0.0.1');
      expect(controller.videoRoute, 'device');
      await loseSession();
      transport.emit(playing(transport.loads.single.contentId, null));
      await controller.load(episode());
      expect(transport.loads, hasLength(2));

      CastAssistantGlitch.store.current = false;
      await controller.load(episode());
      expect(posts, hasLength(2));
      expect(transport.loads.last.contentUrl?.host, '127.0.0.1');
    },
  );
}
