import 'dart:async';
import 'dart:convert';
import 'dart:developer';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:mangayomi/utils/log/logger.dart';

class PageCurlDiagnosticsGlitch {
  static bool Function() enabled = () => AppLogger.enabledGlitch;
  static void Function(String) sink = AppLogger.log;

  final _pending = <_CurlTimingGlitch>[];
  final _paintStarted = <int, int>{};
  _CurlTimingGlitch? _active;
  bool _listening = false;

  void start(
    Object key, {
    required bool previous,
    required bool rtl,
    required bool spread,
  }) {
    if (_active?.key == key) return;
    end();
    _active = _CurlTimingGlitch(
      key,
      previous: previous,
      rtl: rtl,
      spread: spread,
    );
    if (!_listening) {
      SchedulerBinding.instance.addTimingsCallback(_timings);
      _listening = true;
    }
  }

  void paintStart(int index) {
    final active = _active;
    if (active == null) return;
    final frame =
        SchedulerBinding.instance.currentSystemFrameTimeStamp.inMicroseconds;
    active.firstFrame ??= frame;
    active.lastFrame = frame;
    _paintStarted[index] = Timeline.now;
  }

  void captured(int index) {
    final start = _paintStarted[index];
    final active = _active;
    if (start == null || active == null) return;
    final elapsed = Timeline.now - start;
    active.captures++;
    active.captureTotalUs += elapsed;
    if (elapsed > active.captureMaxUs) active.captureMaxUs = elapsed;
  }

  void paintEnd(int index) => _paintStarted.remove(index);

  void end() {
    final active = _active;
    if (active == null) return;
    _active = null;
    _paintStarted.clear();
    if (active.firstFrame != null) {
      _pending.add(active);
      active.timer = Timer(
        const Duration(milliseconds: 1200),
        () => _flush(active, true),
      );
    }
    _stopIfIdle();
  }

  void _timings(List<ui.FrameTiming> frames) {
    for (final frame in frames) {
      final timestamp = frame.timestampInMicroseconds(ui.FramePhase.vsyncStart);
      for (final turn in [?_active, ..._pending]) {
        if (turn.firstFrame == null ||
            timestamp < turn.firstFrame! ||
            timestamp > turn.lastFrame) {
          continue;
        }
        turn.frames++;
        turn.build.add(frame.buildDuration.inMicroseconds);
        turn.raster.add(frame.rasterDuration.inMicroseconds);
        turn.vsync.add(frame.vsyncOverhead.inMicroseconds);
        turn.total.add(frame.totalSpan.inMicroseconds);
      }
    }
  }

  void _flush(_CurlTimingGlitch turn, bool waited) {
    turn.timer?.cancel();
    _pending.remove(turn);
    final summary = {
      'direction': turn.previous ? 'previous' : 'next',
      'reading': turn.rtl ? 'rtl' : 'ltr',
      'view': turn.spread ? 'spread' : 'single',
      'frames': turn.frames,
      'build_us': turn.build.json,
      'raster_us': turn.raster.json,
      'vsync_delay_us': turn.vsync.json,
      'total_us': turn.total.json,
      'snapshot_captures': turn.captures,
      'snapshot_cpu_total_us': turn.captureTotalUs,
      'snapshot_cpu_max_us': turn.captureMaxUs,
      'timing_batch_waited': waited,
    };
    sink('[PageCurl] ${jsonEncode(summary)}');
    _stopIfIdle();
  }

  void _stopIfIdle() {
    if (_listening && _active == null && _pending.isEmpty) {
      SchedulerBinding.instance.removeTimingsCallback(_timings);
      _listening = false;
    }
  }

  void dispose() {
    end();
    for (final turn in _pending.toList()) {
      _flush(turn, false);
    }
  }
}

class _CurlTimingGlitch {
  _CurlTimingGlitch(
    this.key, {
    required this.previous,
    required this.rtl,
    required this.spread,
  });
  final Object key;
  final bool previous, rtl, spread;
  int? firstFrame;
  int lastFrame = 0;
  Timer? timer;
  int frames = 0, captures = 0, captureTotalUs = 0, captureMaxUs = 0;
  final build = _CurlMetricGlitch();
  final raster = _CurlMetricGlitch();
  final vsync = _CurlMetricGlitch();
  final total = _CurlMetricGlitch();
}

class _CurlMetricGlitch {
  int maxUs = 0, over8300 = 0, over16700 = 0;
  void add(int us) {
    if (us > maxUs) maxUs = us;
    if (us > 8300) over8300++;
    if (us > 16700) over16700++;
  }

  Map<String, int> get json => {
    'max': maxUs,
    'over_8_3ms': over8300,
    'over_16_7ms': over16700,
  };
}

class PageCurlCaptureGlitch extends SingleChildRenderObjectWidget {
  const PageCurlCaptureGlitch({
    super.key,
    required this.diagnostics,
    required this.index,
    required super.child,
  });
  final PageCurlDiagnosticsGlitch? Function() diagnostics;
  final int index;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderCurlCaptureGlitch(diagnostics, index);

  @override
  void updateRenderObject(
    BuildContext context,
    covariant RenderProxyBox renderObject,
  ) {
    (renderObject as _RenderCurlCaptureGlitch)
      ..diagnostics = diagnostics
      ..index = index;
  }
}

class _RenderCurlCaptureGlitch extends RenderProxyBox {
  _RenderCurlCaptureGlitch(this.diagnostics, this.index);
  PageCurlDiagnosticsGlitch? Function() diagnostics;
  int index;

  @override
  void paint(PaintingContext context, Offset offset) {
    final timing = diagnostics();
    timing?.paintStart(index);
    try {
      super.paint(context, offset);
    } finally {
      timing?.paintEnd(index);
    }
  }
}
