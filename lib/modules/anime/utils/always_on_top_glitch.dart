import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:window_manager/window_manager.dart' show windowManager;

mixin AlwaysOnTopGlitch<T extends StatefulWidget> on State<T> {
  bool _alwaysOnTop = false;
  bool _toggled = false;

  bool get alwaysOnTop => _alwaysOnTop;
  bool get supportsAlwaysOnTop => !kIsWeb && isDesktop;

  @override
  void initState() {
    super.initState();
    if (supportsAlwaysOnTop) _loadAlwaysOnTop();
  }

  Future<void> _loadAlwaysOnTop() async {
    final pinned = await windowManager.isAlwaysOnTop();
    if (mounted && !_toggled) {
      setState(() => _alwaysOnTop = pinned);
    }
  }

  void toggleAlwaysOnTop() {
    _toggled = true;
    setState(() => _alwaysOnTop = !_alwaysOnTop);
    windowManager.setAlwaysOnTop(_alwaysOnTop);
  }
}
