import 'dart:async';
import 'dart:io';

import 'package:mangayomi/glitch/utils/locale_glitch.dart';
import 'package:flutter/services.dart';
import 'package:mangayomi/services/background_work/background_work.dart';
import 'package:mangayomi/services/background_work/foreground_service.dart';

class ForegroundHoldGlitch {
  ForegroundHoldGlitch._();

  static final _holders = <String>{};

  static void acquire(String holder) => _holders.add(holder);

  static bool release(String holder) {
    _holders.remove(holder);
    return _holders.isNotEmpty;
  }

  static bool get held => _holders.isNotEmpty;
}

String castRouteLabelGlitch(String route, bool ko) => route == 'assistant'
    ? (ko ? '어시스턴트 중계' : 'Assistant relay')
    : (ko ? '기기 중계' : 'Device relay');

class CastForegroundGlitch {
  CastForegroundGlitch._();

  static const holder = 'cast';
  static const _channel = MethodChannel('glitch/cast_activity');

  static Future<void> Function(String method, [Map<String, Object?>? arguments])
  activity = (method, [arguments]) async {
    if (!Platform.isIOS) return;
    try {
      await _channel.invokeMethod<void>(method, arguments);
    } catch (_) {}
  };

  static void start(String title, {String? route}) {
    final ko = appKoGlitch;
    final label = route == null ? null : castRouteLabelGlitch(route, ko);
    unawaited(activity('start', {'title': title, 'route': label ?? ''}));
    if (!ForegroundService.isSupported) return;
    ForegroundHoldGlitch.acquire(holder);
    ForegroundService.start(
      channelName: ko ? '백그라운드 작업' : 'Background work',
      title: ko ? '전송 중' : 'Casting',
      text: label == null ? title : '$label · $title',
      buttons: const [],
      callback: backgroundWorkTaskCallback,
    );
  }

  static void stop({bool keepActivity = false}) {
    if (!keepActivity) unawaited(activity('end'));
    if (!ForegroundService.isSupported) return;
    if (ForegroundHoldGlitch.release(holder)) return;
    ForegroundService.stop();
  }
}
