import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

class LibraryUpdateActivityGlitch {
  LibraryUpdateActivityGlitch._();

  static const _channel = MethodChannel('glitch/library_update_activity');
  static const _interval = Duration(seconds: 1);
  static DateTime? _last;

  static Future<void> Function(String method, [Map<String, Object?>? arguments])
  activity = (method, [arguments]) async {
    if (!Platform.isIOS) return;
    try {
      await _channel.invokeMethod<void>(method, arguments);
    } catch (_) {}
  };

  static void report(int done, int failed, int total, {DateTime? now}) {
    if (total <= 0) return;
    now ??= DateTime.now();
    if (done > 0 && _last != null && now.difference(_last!) < _interval) return;
    _last = now;
    unawaited(
      activity('update', {'done': done, 'failed': failed, 'total': total}),
    );
  }

  static void end() {
    _last = null;
    unawaited(activity('end'));
  }
}
