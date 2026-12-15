import 'dart:async';

import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';

class MediaRemoteGlitch {
  MediaRemoteGlitch(
    Stream<bool> playing, {
    required String title,
    required String series,
    required Future<void> Function() play,
    required Future<void> Function() pause,
    required Future<void> Function() toggle,
  }) {
    _current = this;
    _channel.setMethodCallHandler((call) async {
      await switch (call.method) {
        'play' => play(),
        'pause' => pause(),
        'toggle' => toggle(),
        _ => null,
      };
    });
    _playing = playing.listen((playing) {
      if (_current != this) return;
      _send('update', {'title': title, 'series': series, 'playing': playing});
    });
  }

  MediaRemoteGlitch.player(
    Player player, {
    required String title,
    required String series,
  }) : this(
         player.stream.playing,
         title: title,
         series: series,
         play: player.play,
         pause: player.pause,
         toggle: player.playOrPause,
       );

  static const _channel = MethodChannel('glitch/media_remote');
  static MediaRemoteGlitch? _current;
  StreamSubscription<bool>? _playing;

  static void _send(String method, [Object? arguments]) => unawaited(
    _channel.invokeMethod<void>(method, arguments).catchError((Object _) {}),
  );

  void close() {
    unawaited(_playing?.cancel());
    if (_current != this) return;
    _current = null;
    _channel.setMethodCallHandler(null);
    _send('clear');
  }
}
