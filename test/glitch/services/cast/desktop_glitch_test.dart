import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:bonsoir/bonsoir.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_chrome_cast/flutter_chrome_cast.dart' as cast;
import 'package:flutter_test/flutter_test.dart';
import 'package:wakelock_plus_platform_interface/messages.g.dart';
import 'package:mangayomi/services/cast/channel_glitch.dart';
import 'package:mangayomi/services/cast/controller_glitch.dart';
import 'package:mangayomi/services/cast/desktop_glitch.dart';

const receiver = 'urn:x-cast:com.google.cast.receiver';
const media = 'urn:x-cast:com.google.cast.media';
const heartbeat = 'urn:x-cast:com.google.cast.tp.heartbeat';

class _Receiver {
  late SecureServerSocket server;
  final sockets = <SecureSocket>[];
  final requests = <(CastPacketGlitch, Map<String, dynamic>)>[];
  Map<String, dynamic>? application;
  Map<String, dynamic>? movie;
  bool rejectLaunch = false;
  bool requirePlatformHeartbeat = false;
  Completer<void>? heartbeatReply;
  bool rejectPause = false;
  int session = 0;
  double time = 0;
  String player = 'PLAYING';
  String? manifest;
  String? comicId;
  String? sender;

  Future<void> start() async {
    const pem = 'test/glitch/services/http/fixtures/tls_glitch.pem';
    final context = SecurityContext()
      ..useCertificateChain(pem)
      ..usePrivateKey(pem);
    server = await SecureServerSocket.bind(
      InternetAddress.loopbackIPv4,
      0,
      context,
    );
    server.listen((socket) {
      sockets.add(socket);
      unawaited(socket.done.then<void>((_) {}, onError: (Object _) {}));
      CastPacketGlitch.decode(socket).listen((packet) async {
        final data = jsonDecode(packet.payload) as Map<String, dynamic>;
        requests.add((packet, data));
        sender = packet.source;
        final type = data['type'];
        if (packet.namespace == receiver) {
          if (type == 'LAUNCH') {
            if (requirePlatformHeartbeat) {
              heartbeatReply = Completer<void>();
              socket.add(
                const CastPacketGlitch(
                  'receiver-0',
                  'sender-0',
                  heartbeat,
                  '{"type":"PING"}',
                ).encode(),
              );
              try {
                await heartbeatReply!.future.timeout(
                  const Duration(seconds: 1),
                );
              } on TimeoutException {
                socket.destroy();
                return;
              }
            }
            expect(data['appId'], castApplicationIdGlitch);
            if (rejectLaunch) {
              reply(socket, packet, {
                'type': 'LAUNCH_ERROR',
                'requestId': data['requestId'],
              });
              return;
            }
            application = {
              'appId': castApplicationIdGlitch,
              'transportId': 'app-1',
              'sessionId': 'session-1',
            };
          } else if (type == 'STOP') {
            expect(data['sessionId'], 'session-1');
            return;
          }
          reply(socket, packet, {
            'type': 'RECEIVER_STATUS',
            'requestId': data['requestId'],
            'status': {
              'volume': {'level': .6},
              'applications': [
                {
                  'appId': 'OTHERAPP',
                  'transportId': 'other',
                  'sessionId': 'other-session',
                },
                if (application != null) application,
              ],
            },
          });
        } else if (packet.namespace == media) {
          if (type == 'LOAD') {
            movie = Map<String, dynamic>.from(data['media'] as Map)
              ..['duration'] = 120;
            time = (data['currentTime'] as num).toDouble();
            session++;
            player = 'PLAYING';
          } else if (type == 'PAUSE') {
            if (rejectPause) {
              reply(socket, packet, {
                'type': 'INVALID_REQUEST',
                'requestId': data['requestId'],
              });
              return;
            }
            player = 'PAUSED';
          } else if (type == 'PLAY') {
            player = 'PLAYING';
          } else if (type == 'SEEK') {
            expect(data.containsKey('resumeState'), false);
            time = (data['currentTime'] as num).toDouble();
          } else if (type == 'STOP') {
            movie = null;
          }
          if (['PLAY', 'PAUSE', 'SEEK', 'STOP'].contains(type)) {
            expect(data['mediaSessionId'], session);
          }
          reply(socket, packet, {
            'type': 'MEDIA_STATUS',
            'requestId': data['requestId'],
            'status': [
              if (movie != null)
                {
                  'mediaSessionId': session,
                  'playerState': player,
                  'currentTime': time,
                  if (type == 'LOAD') 'media': movie,
                },
            ],
          });
        } else if (packet.namespace == castNamespaceGlitch) {
          if (type == 'LOAD') {
            manifest = data['manifest'] as String;
            comicId = data['id'] as String;
          }
          if (type == 'LOAD' || type == 'PAGE') {
            reply(socket, packet, {
              'v': 1,
              'id': comicId,
              'type': 'STATE',
              'page': data['page'],
              'loaded': true,
              'touchpad': true,
            });
          }
        } else if (packet.namespace == heartbeat && type == 'PONG') {
          if (packet.source == 'sender-0' &&
              heartbeatReply?.isCompleted == false) {
            heartbeatReply!.complete();
          }
        } else if (packet.namespace == heartbeat && type == 'PING') {
          reply(socket, packet, {'type': 'PONG'});
        }
      }, onError: (Object _) {});
    }, onError: (Object _) {});
  }

  void reply(
    SecureSocket socket,
    CastPacketGlitch request,
    Map<String, dynamic> data,
  ) {
    final bytes = CastPacketGlitch(
      request.destination,
      request.source,
      request.namespace,
      jsonEncode(data),
    ).encode();
    socket.add(bytes.sublist(0, 2));
    socket.add(bytes.sublist(2));
  }

  DesktopCastDeviceGlitch get device => DesktopCastDeviceGlitch(
    deviceID: 'tv',
    friendlyName: 'Test TV',
    addresses: [InternetAddress.loopbackIPv4],
    port: server.port,
  );

  Future<void> close() async {
    for (final socket in sockets) {
      socket.destroy();
    }
    await server.close();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = null;

  test('Cast framing accepts fragmented/coalesced protobuf and rejects oversized/truncated frames', () async {
    const packet = CastPacketGlitch('s', 'r', 'n', '{}');
    final golden = Uint8List.fromList([
      0,
      0,
      0,
      17,
      8,
      0,
      18,
      1,
      115,
      26,
      1,
      114,
      34,
      1,
      110,
      40,
      0,
      50,
      2,
      123,
      125,
    ]);
    expect(packet.encode(), golden);
    final messages = await CastPacketGlitch.decode(
      Stream.fromIterable([
        golden.sublist(0, 1),
        golden.sublist(1, 7),
        [...golden.sublist(7), ...golden],
      ]),
    ).toList();
    expect(messages.map((m) => m.payload), ['{}', '{}']);
    await expectLater(
      CastPacketGlitch.decode(Stream.value([0, 1, 0, 1])).drain<void>(),
      throwsFormatException,
    );
    await expectLater(
      CastPacketGlitch.decode(Stream.value(golden.sublist(0, 12)))
          .drain<void>(),
      throwsFormatException,
    );
  });

  test('receiver image errors keep their cause instead of becoming connection errors', () async {
    final controller = CastControllerGlitch(
      transport: DesktopCastTransportGlitch(),
    );
    addTearDown(controller.dispose);
    await controller.run(() async => throw StateError('cast_image'));
    expect(controller.error, 'image');
  });

  test('discovery keeps resolved display receivers and prefers IPv4', () {
    final service = BonsoirService(
      name: 'fallback',
      type: '_googlecast._tcp',
      port: 8009,
      hostAddresses: ['invalid', 'fe80::1', '::1', 'fd00::1', '192.168.1.3'],
      attributes: {'fn': 'Living room', 'id': 'abc', 'ca': '5'},
    );
    final device = DesktopCastDeviceGlitch.fromService(service)!;
    expect(device.deviceID, 'abc');
    expect(device.friendlyName, 'Living room');
    expect(device.addresses.map((a) => a.address), ['192.168.1.3', 'fd00::1']);
    expect(
      DesktopCastDeviceGlitch.fromService(
        service.copyWith(attributes: {'ca': '4'}),
      ),
      null,
    );
    expect(
      DesktopCastDeviceGlitch.fromService(service.copyWith(hostAddresses: [])),
      null,
    );
  });

  test('TLS receiver launches the correct app, controls video, merges partial status and reconnects', () async {
    final tv = _Receiver();
    final transport = DesktopCastTransportGlitch();
    await tv.start();
    addTearDown(() async {
      await transport.dispose();
      await tv.close();
    });
    await transport.connect(tv.device);
    expect(transport.connected, true);
    expect(transport.device?.friendlyName, 'Test TV');
    expect(transport.localAddress, InternetAddress.loopbackIPv4);
    expect(transport.volume, .6);
    await transport.loadMedia(
      cast.GoogleCastMediaInformation(
        contentId: 'video-1',
        contentUrl: Uri.parse('http://127.0.0.1/video'),
        contentType: 'video/mp4',
        streamType: cast.CastMediaStreamType.buffered,
      ),
      const Duration(seconds: 12),
    );
    expect(tv.time, 12);
    expect(
      transport.mediaStatus!.mediaInformation!.duration,
      const Duration(seconds: 120),
    );
    await transport.pause();
    expect(
      transport.mediaStatus!.playerState,
      cast.CastMediaPlayerState.paused,
    );
    expect(transport.mediaStatus!.mediaInformation!.contentId, 'video-1');
    await transport.seek(const Duration(milliseconds: 30250));
    expect(tv.time, 30.25);
    await transport.play();
    expect(
      transport.mediaStatus!.playerState,
      cast.CastMediaPlayerState.playing,
    );
    transport.setVolume(.4);
    await transport.pause();
    expect(
      tv.requests.any(
        (r) =>
            r.$1.namespace == receiver &&
            r.$2['type'] == 'SET_VOLUME' &&
            (r.$2['volume'] as Map)['level'] == .4,
      ),
      true,
    );
    tv.rejectPause = true;
    await expectLater(transport.pause(), throwsStateError);
    expect(transport.connected, true);
    await transport.stop();
    expect(transport.mediaStatus, null);
    await transport.disconnect();
    expect(transport.connected, false);
    await transport.connect(tv.device);
    expect(tv.requests.where((r) => r.$2['type'] == 'LAUNCH'), hasLength(1));
    final lost = transport.sessionChanges.firstWhere(
      (_) => !transport.connected,
    );
    tv.sockets.last.destroy();
    await lost.timeout(const Duration(seconds: 2));
    expect(transport.connected, false);
  });

  test(
    'platform heartbeat is answered while the receiver is launching',
    () async {
      final tv = _Receiver()..requirePlatformHeartbeat = true;
      final transport = DesktopCastTransportGlitch();
      await tv.start();
      addTearDown(() async {
        await transport.dispose();
        await tv.close();
      });
      await transport.connect(tv.device);
      expect(transport.connected, true);
      expect(tv.heartbeatReply!.isCompleted, true);
      final connections = tv.requests.where((r) => r.$2['type'] == 'CONNECT');
      expect(connections, isNotEmpty);
      for (final request in connections) {
        expect(request.$2['origin'], isEmpty);
        expect(request.$2['connType'], 0);
        expect(request.$2['userAgent'], contains('Mangayomi Glitch'));
      }
    },
  );

  test(
    'launch failure resets connection and permits another attempt',
    () async {
      final tv = _Receiver()..rejectLaunch = true;
      final transport = DesktopCastTransportGlitch();
      await tv.start();
      addTearDown(() async {
        await transport.dispose();
        await tv.close();
      });
      await expectLater(
        transport.connect(tv.device),
        throwsA(
          isA<DesktopCastConnectionErrorGlitch>().having(
            (e) => e.stage,
            'stage',
            'launch',
          ),
        ),
      );
      expect(transport.connected, false);
      tv.rejectLaunch = false;
      await transport.connect(tv.device);
      expect(transport.connected, true);
    },
  );

  test('desktop controller sends comic manifest and page commands through the existing relay', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const channel = BasicMessageChannel<Object?>(
      'dev.flutter.pigeon.wakelock_plus_platform_interface.WakelockPlusApi.isEnabled',
      WakelockPlusApi.pigeonChannelCodec,
    );
    const toggle = BasicMessageChannel<Object?>(
      'dev.flutter.pigeon.wakelock_plus_platform_interface.WakelockPlusApi.toggle',
      WakelockPlusApi.pigeonChannelCodec,
    );
    messenger.setMockDecodedMessageHandler(
      channel,
      (_) async => [IsEnabledMessage(enabled: false)],
    );
    messenger.setMockDecodedMessageHandler(toggle, (_) async => [null]);
    final tv = _Receiver();
    await tv.start();
    final transport = DesktopCastTransportGlitch(
      resolveLocalAddress: (peer) async {
        expect(peer, InternetAddress.loopbackIPv4);
        return InternetAddress.loopbackIPv6;
      },
    );
    final controller = CastControllerGlitch(transport: transport);
    final directory = await Directory.systemTemp.createTemp('desktop-cast-');
    final file = File('${directory.path}/page.png');
    await file.writeAsBytes([1, 2, 3, 4]);
    addTearDown(() async {
      await controller.disconnect();
      controller.dispose();
      await tv.close();
      await directory.delete(recursive: true);
      messenger.setMockDecodedMessageHandler(channel, null);
      messenger.setMockDecodedMessageHandler(toggle, null);
    });
    await controller.connect(tv.device);
    final pages = <int>[];
    await controller.load(
      CastContentGlitch.comic(
        owner: 'comic',
        title: 'Test',
        pages: [() async => file, () async => file],
        page: 0,
        onPage: pages.add,
      ),
    );
    expect(controller.loaded, true);
    expect(Uri.parse(tv.manifest!).host, '::1');
    expect(transport.localAddress, InternetAddress.loopbackIPv6);
    final http = HttpClient();
    addTearDown(() => http.close(force: true));
    final response = await (await http.getUrl(Uri.parse(tv.manifest!))).close();
    final manifest =
        jsonDecode(await response.transform(utf8.decoder).join()) as Map;
    expect(manifest['pages'], hasLength(2));
    final image = await (await http.getUrl(
      Uri.parse((manifest['pages'] as List).first as String),
    )).close();
    expect(await image.expand((chunk) => chunk).toList(), [1, 2, 3, 4]);
    final changed = transport.messages.firstWhere(
      (message) => (jsonDecode(message) as Map)['page'] == 1,
    );
    await controller.comicPage(1);
    await changed;
    expect(controller.page, 1);
    expect(pages, [0, 1]);
    controller.stopOwner('comic');
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(controller.connected, true);
    expect(controller.content, null);
  });
}
