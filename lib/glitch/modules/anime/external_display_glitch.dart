import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:mangayomi/glitch/services/cast/controller_glitch.dart';
import 'package:mangayomi/glitch/utils/locale_glitch.dart';
import 'package:mangayomi/utils/error_toast.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
// ignore: implementation_imports
import 'package:media_kit_video/src/video_controller/android_video_controller/android_video_controller.dart';
import 'package:shiori/shiori.dart';

class DisplayRouteGlitch {
  DisplayRouteGlitch(this.attach, this.detach, this.changed, this.failed);

  final Future<void> Function() attach;
  final Future<void> Function() detach;
  final VoidCallback changed;
  final void Function(Object) failed;
  bool active = false;
  bool busy = false;
  bool _wanted = false;
  Future<void> _pending = Future.value();

  Future<void> select(bool external) {
    _wanted = external;
    if (!busy && active != external) {
      busy = true;
      changed();
      _pending = _switch();
    }
    return _pending;
  }

  Future<void> _switch() async {
    try {
      while (_wanted != active) {
        if (_wanted) {
          try {
            await attach();
            active = true;
          } catch (error) {
            _wanted = false;
            await detach();
            failed(error);
          }
        } else {
          active = false;
          await detach();
        }
      }
    } catch (error) {
      failed(error);
    } finally {
      busy = false;
      changed();
    }
  }
}

class ExternalDisplayGlitch {
  ExternalDisplayGlitch(
    this.controller,
    this.cast,
    this.libass,
    this.font,
    this.refresh,
    int? episode,
  ) {
    if (!supported) return;
    final resume = episode != null && _next == episode;
    _clearHandoff();
    final previous = _current;
    _current = this;
    cast.addListener(_casting);
    _channel.setMethodCallHandler(_event);
    unawaited(_watch(previous?.close() ?? _cleanup, resume));
  }

  static const _channel = MethodChannel('glitch/external_display');
  static ExternalDisplayGlitch? _current;
  static int? _next;
  static Future<void>? _cleanup;
  Future<void>? _closing;
  static bool get supported =>
      defaultTargetPlatform == TargetPlatform.android ||
      defaultTargetPlatform == TargetPlatform.iOS;

  static Timer? _expiry;

  static void _clearHandoff() {
    _expiry?.cancel();
    _expiry = null;
    _next = null;
  }

  static void handoff(int? episode) {
    _clearHandoff();
    final owner = _current;
    if (episode == null ||
        owner == null ||
        !owner.route.active ||
        owner.route.busy) {
      return;
    }
    _next = episode;
    _expiry = Timer(const Duration(seconds: 30), () {
      _clearHandoff();
      if (owner._closed) unawaited(owner._unwatch());
    });
  }

  final VideoController controller;
  final CastControllerGlitch cast;
  final bool libass;
  final Future<void> Function() font;
  final VoidCallback refresh;
  late final route = DisplayRouteGlitch(_attach, _detach, _refresh, _failed);
  int _generation = 0;
  bool _available = false;
  bool _closed = false;
  bool _foreground = true;
  bool _castingNow = false;
  int? _handle;
  bool _routed = false;
  bool _subtitles = false;
  bool _pip = false;

  bool get _allowed => !_closed && _foreground && !cast.connected && _available;

  void _refresh() {
    if (!_closed) refresh();
  }

  void _failed(Object error) {
    if (_allowed) {
      toastError(
        error,
        source: 'external_display',
        message: appKoGlitch
            ? '외부 화면에 연결하지 못했습니다.'
            : 'Could not connect to the external display.',
      );
    }
  }

  Future<void> _watch(Future<void>? previous, bool resume) async {
    await previous;
    if (_closed) return;
    try {
      _available = await _channel.invokeMethod<bool>('watch') ?? false;
      _castingNow = cast.connected;
      _refresh();
      if (resume && _allowed) {
        final generation = _generation;
        await controller.waitUntilFirstFrameRendered;
        if (generation == _generation && _allowed) await route.select(true);
      }
    } on MissingPluginException {
      return;
    } on PlatformException catch (error) {
      _failed(error);
    }
  }

  void _casting() {
    if (cast.connected == _castingNow) return;
    _castingNow = cast.connected;
    if (_castingNow) unawaited(_returnLocal());
    _refresh();
  }

  Future<void> _returnLocal() {
    _generation++;
    _clearHandoff();
    return route.select(false);
  }

  Future<void> _event(MethodCall call) async {
    if (_closed) {
      if (call.method == 'available' &&
          call.arguments == false &&
          _current == this) {
        _clearHandoff();
        await _unwatch();
      }
      return;
    }
    if (call.method == 'available') {
      _available = call.arguments == true;
      if (!_available) await _returnLocal();
      _refresh();
    } else if (call.method == 'lost' && call.arguments == _handle) {
      await _returnLocal();
    }
  }

  void playbackError(String error) {
    if (_handle != null &&
        (error.toLowerCase().contains('video output') ||
            error.contains('EGL_BAD_SURFACE') ||
            error.contains('EGL_BAD_NATIVE_WINDOW'))) {
      unawaited(_returnLocal());
    }
  }

  void lifecycle(AppLifecycleState state) {
    if (!supported || _closed) return;
    if (state == AppLifecycleState.resumed) {
      _foreground = true;
      unawaited(_watch(null, false));
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      _foreground = false;
      unawaited(_returnLocal());
    }
  }

  Future<void> _attach() async {
    final pip = controller.pictureInPicture;
    if (!_allowed || await pip.isActive()) {
      throw StateError('Display unavailable');
    }
    final platform = await controller.platform.future;
    final size = controller.rect.value;
    if (!_allowed || size == null || size.shortestSide <= 1) {
      throw StateError('No video frame');
    }
    _handle = await controller.player.handle;
    controller.externalDisplayGlitch = true;
    _pip = await pip.isSupported();
    if (_pip) await pip.setAutoEnter(enabled: false);
    if (!libass) {
      await font();
      _subtitles = true;
      await _showSubtitles(true);
    }
    if (!_allowed) throw StateError('Display disconnected');
    final surface = await _channel.invokeMethod<int>('attach', {
      'handle': _handle,
      'width': size.width.round(),
      'height': size.height.round(),
    });
    if (surface == null || surface == 0) throw StateError('Missing surface');
    if (platform is AndroidVideoController) {
      _routed = true;
      await platform.setDisplayGlitch(surface);
    }
  }

  Future<void> _showSubtitles(bool enabled) async {
    final native = controller.player.platform as NativePlayer;
    for (final option in ['sub-visibility', 'secondary-sub-visibility']) {
      await native.setProperty(option, enabled ? 'yes' : 'no');
    }
  }

  Future<void> _detach() async {
    controller.externalDisplayGlitch = false;
    final handle = _handle;
    _handle = null;
    if (handle == null) return;
    Future<void> restore(Future<void> Function() action) async {
      try {
        await action();
      } catch (error) {
        _failed(error);
      }
    }

    if (_routed) {
      _routed = false;
      await restore(() async {
        final platform =
            await controller.platform.future as AndroidVideoController;
        await platform.setDisplayGlitch(null);
      });
    }
    await restore(
      () => _channel.invokeMethod<void>('detach', {'handle': handle}),
    );
    if (_subtitles) {
      _subtitles = false;
      await restore(() => _showSubtitles(false));
    }
    if (_pip && !_closed) {
      await restore(
        () => controller.pictureInPicture.setAutoEnter(enabled: true),
      );
    }
    _pip = false;
  }

  Widget actions(Widget castButton) {
    if (!supported || (!_allowed && !route.active)) return castButton;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (!route.active && !route.busy) castButton,
        Builder(
          builder: (context) {
            final ko = context.koGlitch;
            final here = ko ? '이 기기' : 'This device';
            final there = ko ? '외부 화면' : 'External display';
            return ShioriOverlayIconButton(
              icon: Icon(
                route.active ? Symbols.devices_rounded : Symbols.tv_rounded,
              ),
              tooltip: route.active ? here : there,
              emphasized: route.active,
              onPressed: route.busy
                  ? null
                  : () async {
                      final generation = _generation;
                      final picked = await showShioriChoice<bool>(
                        context,
                        title: ko ? '영상 출력' : 'Video output',
                        selected: route.active,
                        options: [
                          ShioriChoice(false, here),
                          ShioriChoice(true, there),
                        ],
                      );
                      if (picked != null &&
                          !_closed &&
                          generation == _generation &&
                          (!picked || _allowed)) {
                        await route.select(picked);
                      }
                    },
            );
          },
        ),
      ],
    );
  }

  Widget controls(BuildContext context, Widget child) => !supported
      ? child
      : Stack(
          fit: StackFit.expand,
          children: [
            if (route.active)
              ColoredBox(color: Theme.of(context).colorScheme.scrim),
            child,
          ],
        );

  Future<void> close() => _closing ??= _cleanup = _close();

  Future<void> _close() async {
    if (!supported) return;
    _closed = true;
    cast.removeListener(_casting);
    await route.select(false);
    if (_next == null) await _unwatch();
  }

  Future<void> _unwatch() async {
    if (_current != this) return;
    _current = null;
    _channel.setMethodCallHandler(null);
    try {
      await _channel.invokeMethod<bool>('unwatch');
    } on MissingPluginException {
      return;
    } on PlatformException catch (error) {
      recordError(error, source: 'external_display');
    }
  }
}
