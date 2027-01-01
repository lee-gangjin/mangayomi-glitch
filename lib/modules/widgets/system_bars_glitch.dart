import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

SystemUiOverlayStyle systemBarsStyleGlitch(Color background) {
  final light =
      ThemeData.estimateBrightnessForColor(background) == Brightness.dark;
  return SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    systemNavigationBarColor: Colors.transparent,
    systemNavigationBarDividerColor: Colors.transparent,
    systemStatusBarContrastEnforced: false,
    systemNavigationBarContrastEnforced: false,
    statusBarIconBrightness: light ? Brightness.light : Brightness.dark,
    statusBarBrightness: light ? Brightness.dark : Brightness.light,
    systemNavigationBarIconBrightness: light
        ? Brightness.light
        : Brightness.dark,
  );
}

class SystemBarsGlitch extends StatelessWidget {
  const SystemBarsGlitch({super.key, required this.color, required this.child});
  final Color color;
  final Widget child;

  @override
  Widget build(BuildContext context) => Platform.isAndroid
      ? AnnotatedRegion<SystemUiOverlayStyle>(
          value: systemBarsStyleGlitch(color),
          child: child,
        )
      : child;
}
