import 'dart:async';
import 'dart:io';

import 'package:mangayomi/glitch/utils/locale_glitch.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';
import 'package:mangayomi/repositories/chapter_repository.dart';
import 'package:mangayomi/router/router.dart';
import 'package:permission_handler/permission_handler.dart';

import 'engine_glitch.dart';

import 'package:mangayomi/glitch/models/download_job_glitch.dart';
import 'package:mangayomi/glitch/services/engine_workers_glitch.dart';

typedef DownloadTitleGlitch = ({String series, String chapter});

class DownloadServiceGlitch with WidgetsBindingObserver {
  DownloadServiceGlitch({
    bool? supported,
    Future<void> Function(String, Map<String, Object>?)? send,
    DownloadTitleGlitch Function(int id)? title,
  }) : supported = supported ?? Platform.isAndroid,
       _send = send ?? _invoke,
       _title = title ?? _stored;

  static final instance = DownloadServiceGlitch();
  static const _channel = MethodChannel(
    'com.kodjodevf.mangayomi.glitch/downloads',
  );

  static Future<void> _invoke(String method, Map<String, Object>? data) =>
      _channel.invokeMethod<void>(method, data);

  static DownloadTitleGlitch _stored(int id) {
    final chapter = chapterRepository.findByIdSync(id);
    if (chapter != null && !chapter.manga.isLoaded) chapter.manga.loadSync();
    return (
      series: chapter?.manga.value?.name?.trim() ?? '',
      chapter: chapter?.name?.trim() ?? '',
    );
  }

  final bool supported;
  final Future<void> Function(String, Map<String, Object>?) _send;
  final DownloadTitleGlitch Function(int id) _title;
  final running = ValueNotifier(false);
  final _session = <int>{};
  final _completed = <int>{};
  final _failed = <int>{};
  DownloadEngineGlitch? _engine;
  Future<void> _tail = Future.value();
  Timer? _throttle;
  int _translations = 0;
  bool _unavailable = false, _asked = false;
  bool? _native = false;
  String? _sent;

  void attach(DownloadEngineGlitch engine, {required void Function() onStop}) {
    if (!supported || _engine != null) return;
    _engine = engine;
    engine.queue.addListener(_changed);
    engine.activity.addListener(_changed);
    WidgetsBinding.instance.addObserver(this);
    _channel.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'stop':
          onStop();
          await halt();
        case 'timeout':
          engine.hold();
          await halt();
        case 'unavailable':
          _native = null;
          _unavailable = true;
          running.value = false;
        case 'open':
          final context = navigatorKey.currentContext;
          if (context != null && context.mounted) {
            unawaited(context.push('/downloadQueue'));
          }
        case 'release':
          stopEngineWorkersGlitch();
      }
    });
    _changed();
  }

  void askPermission() {
    if (!supported || _asked) return;
    _asked = true;
    unawaited(Permission.notification.request().then((_) {}, onError: (_) {}));
  }

  void completed(int id) {
    if (_session.contains(id)) _completed.add(id);
    _changed();
  }

  void failed(int id) {
    if (_session.contains(id)) _failed.add(id);
    _changed();
  }

  Future<void> halt() {
    _translations = 0;
    return flush();
  }

  Future<void> translations(int remaining) {
    _translations = remaining;
    return flush();
  }

  void _changed() {
    _throttle ??= Timer(const Duration(milliseconds: 500), () {
      _throttle = null;
      unawaited(flush());
    });
  }

  Map<String, Object>? _notice() {
    final engine = _engine;
    final ko = appKoGlitch;
    final queue = engine?.queue.value;
    final pending = queue?.pending ?? const <int>{};
    final working =
        engine != null &&
        !engine.paused &&
        !engine.held &&
        pending.length > (queue?.blocked ?? 0);
    if (pending.isEmpty) {
      _session.clear();
      _completed.clear();
      _failed.clear();
    } else {
      _session.addAll(pending);
      _completed.removeAll(pending);
      _failed.removeAll(pending);
    }
    if (_unavailable || (!working && _translations <= 0)) return null;
    if (!working) {
      return {
        'series': ko ? '다운로드 번역' : 'Download translation',
        'chapter': ko
            ? '$_translations회차 남음'
            : '$_translations chapters remaining',
        'percent': -1,
        'count': _translations,
        'total': _translations,
        'completed': 0,
        'failed': 0,
        'current': 1,
        'overallPercent': 0,
        'ko': ko,
      };
    }
    final activity = engine.activity.value;
    final current = activity.keys.firstOrNull ?? pending.first;
    final state = activity[current];
    final title = _title(current);
    final total = _session.length;
    final moving = activity.values.fold<double>(
      0,
      (sum, entry) => sum + entry.fraction,
    );
    return {
      'series': title.series,
      'chapter': title.chapter,
      'percent': state == null || state.stage == DownloadStageGlitch.preparing
          ? -1
          : (state.fraction * 100).floor().clamp(0, 100),
      'count': pending.length,
      'total': total,
      'completed': _completed.length,
      'failed': _failed.length,
      'current': (_completed.length + _failed.length + 1).clamp(1, total),
      'overallPercent': ((_completed.length + moving) * 100 ~/ total).clamp(
        0,
        100,
      ),
      'ko': ko,
    };
  }

  Future<void> flush() {
    if (!supported) return Future.value();
    return _tail = _tail.then((_) async {
      final notice = _notice();
      final active = notice != null;
      final signature = '$notice';
      if (_native == active && (!active || signature == _sent)) return;
      try {
        await _send(active ? 'update' : 'stop', notice);
        _native = active;
        _sent = signature;
        running.value = active;
      } catch (error) {
        _native = null;
        _unavailable = true;
        running.value = false;
        debugPrint(
          '[GlitchDownloads] ${error is PlatformException ? error.code : error.runtimeType}',
        );
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    _unavailable = false;
    _native = null;
    unawaited(flush());
  }
}
