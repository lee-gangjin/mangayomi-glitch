import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/glitch/services/media_remote_glitch.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('glitch/media_remote');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final sent = <MethodCall>[];

  setUp(() {
    sent.clear();
    messenger.setMockMethodCallHandler(channel, (call) async {
      sent.add(call);
      return null;
    });
  });

  Future<void> remote(String method) => messenger.handlePlatformMessage(
    channel.name,
    channel.codec.encodeMethodCall(MethodCall(method)),
    (_) {},
  );

  MediaRemoteGlitch open(Stream<bool> playing, List<String> log, String tag) =>
      MediaRemoteGlitch(
        playing,
        title: tag,
        series: 'series',
        play: () async => log.add('$tag play'),
        pause: () async => log.add('$tag pause'),
        toggle: () async => log.add('$tag toggle'),
      );

  test('reports playback and runs remote commands', () async {
    final playing = StreamController<bool>();
    final log = <String>[];
    final remoteGlitch = open(playing.stream, log, 'a');

    playing.add(true);
    await pumpEventQueue();
    expect(sent.single.method, 'update');
    expect(sent.single.arguments, {
      'title': 'a',
      'series': 'series',
      'playing': true,
    });

    await remote('pause');
    await remote('play');
    await remote('toggle');
    expect(log, ['a pause', 'a play', 'a toggle']);

    remoteGlitch.close();
    await pumpEventQueue();
    expect(sent.last.method, 'clear');
    await remote('pause');
    expect(log, hasLength(3));
    await playing.close();
  });

  test('an older player closing keeps the next one connected', () async {
    final log = <String>[];
    final older = open(const Stream.empty(), log, 'old');
    final newer = open(const Stream.empty(), log, 'new');

    older.close();
    await pumpEventQueue();
    expect(sent, isEmpty);
    await remote('toggle');
    expect(log, ['new toggle']);

    newer.close();
  });
}
