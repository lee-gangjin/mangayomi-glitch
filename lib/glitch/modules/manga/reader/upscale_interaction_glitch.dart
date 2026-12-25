import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:mangayomi/glitch/services/download_engine/android_service_glitch.dart';

import 'package:mangayomi/glitch/services/upscale/upscale_engine_glitch.dart';

class UpscaleReaderSurfaceGlitch extends StatefulWidget {
  const UpscaleReaderSurfaceGlitch({
    super.key,
    required this.child,
    this.engine,
    this.backgroundDownloads,
    this.backgroundColor,
  });

  final Widget child;
  final UpscaleEngineGlitch? engine;
  final ValueNotifier<bool>? backgroundDownloads;
  final Color? backgroundColor;

  @override
  State<UpscaleReaderSurfaceGlitch> createState() =>
      _UpscaleReaderSurfaceGlitchState();
}

class _UpscaleReaderSurfaceGlitchState extends State<UpscaleReaderSurfaceGlitch>
    with WidgetsBindingObserver {
  final _pointers = <int>{};
  Timer? _idle;
  bool _background = false;
  late final _downloads =
      widget.backgroundDownloads ?? DownloadServiceGlitch.instance.running;
  late final _engine = widget.engine ?? UpscaleEngineGlitch.instance;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _downloads.addListener(_defer);
    _background =
        WidgetsBinding.instance.lifecycleState != null &&
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed;
    _defer();
  }

  void _defer() {
    if (!mounted) return;
    _idle?.cancel();
    if (_background && _downloads.value) {
      _engine.setPaused(this, false);
      return;
    }
    _engine.setPaused(this, true);
    _idle = Timer(const Duration(milliseconds: 600), () {
      if (_pointers.isEmpty && !_background) _engine.setPaused(this, false);
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _background = state != AppLifecycleState.resumed;
    if (_background) _pointers.clear();
    _defer();
  }

  @override
  Widget build(BuildContext context) => Material(
    color: widget.backgroundColor,
    child: Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (event) {
        _pointers.add(event.pointer);
        _defer();
      },
      onPointerUp: (event) {
        _pointers.remove(event.pointer);
        _defer();
      },
      onPointerCancel: (event) {
        _pointers.remove(event.pointer);
        _defer();
      },
      onPointerSignal: (_) => _defer(),
      onPointerPanZoomStart: (event) {
        _pointers.add(event.pointer);
        _defer();
      },
      onPointerPanZoomEnd: (event) {
        _pointers.remove(event.pointer);
        _defer();
      },
      child: NotificationListener<ScrollNotification>(
        onNotification: (_) {
          _defer();
          return false;
        },
        child: widget.child,
      ),
    ),
  );

  @override
  void dispose() {
    _idle?.cancel();
    _downloads.removeListener(_defer);
    _engine.setPaused(this, false);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }
}
