import 'package:flutter/services.dart';
import 'package:mangayomi/utils/platform_utils.dart';

class PlayerOrientationGlitch {
  static bool handoff = false;
  static bool desktop = isDesktop;

  static void release() {
    if (handoff) {
      handoff = false;
      return;
    }
    if (desktop) return;
    SystemChrome.setPreferredOrientations([
      DeviceOrientation.portraitUp,
      DeviceOrientation.portraitDown,
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);
  }
}
