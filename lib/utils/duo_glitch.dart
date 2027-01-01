import 'package:mangayomi/providers/always_show_bars_glitch.dart';
import 'package:mangayomi/providers/chrome_options_glitch.dart';

import 'dart:async';
import 'dart:io';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/widgets.dart';

class DuoGlitch {
  DuoGlitch._();

  static const model = 'iPhone19,4';
  static bool current = false;
  static Future<String> Function() machine = () async =>
      Platform.environment['SIMULATOR_MODEL_IDENTIFIER'] ??
      (await DeviceInfoPlugin().iosInfo).utsname.machine;

  static Future<void> load() async {
    if (!Platform.isIOS) return;
    try {
      current = await machine() == model;
    } catch (_) {
      current = false;
    }
  }
}

bool duoFoldedGlitch(Size size) => DuoGlitch.current && size.shortestSide < 600;

bool duoRailGlitch(Size size) =>
    DuoGlitch.current && (duoFoldedGlitch(size) || size.width > size.height);

Widget? tabletLayoutGlitch(BuildContext context, Widget child) =>
    duoRailGlitch(MediaQuery.sizeOf(context))
    ? Row(children: [Expanded(child: child)])
    : null;

bool duoExpandedPortraitGlitch(Size size) =>
    DuoGlitch.current && !duoFoldedGlitch(size) && size.height > size.width;

bool readerPageTopSafeGlitch(BuildContext context, bool fullScreen) =>
    (!fullScreen ||
        AlwaysShowBarsGlitch.alwaysShow(SystemBarsSurfaceGlitch.manga)) &&
    !duoExpandedPortraitGlitch(MediaQuery.sizeOf(context));

bool readerPageRightSafeGlitch(BuildContext context) => !DuoGlitch.current;

final readerChromeVisibleGlitch = ValueNotifier<bool>(false);

class DuoReaderTurnGlitch {
  DuoReaderTurnGlitch._();

  static Object? _owner;
  static void Function(bool forward)? turn;
  static void Function()? menu;

  static void attach(
    Object owner,
    void Function(bool forward) value, [
    void Function()? toggle,
  ]) {
    _owner = owner;
    turn = value;
    menu = toggle;
  }

  static void detach(Object owner) {
    if (_owner != owner) return;
    _owner = null;
    turn = null;
    menu = null;
  }
}

bool duoReaderRailGlitch(Size size) =>
    duoFoldedGlitch(size) && ChromeOptionGlitch.duoReaderRail.current;

bool duoReaderRailViewGlitch() {
  final view = WidgetsBinding.instance.platformDispatcher.views.firstOrNull;
  return view != null &&
      duoReaderRailGlitch(view.physicalSize / view.devicePixelRatio);
}

void syncReaderChromeGlitch(bool visible) {
  if (!DuoGlitch.current) return;
  scheduleMicrotask(() {
    if (DuoGlitch.current) readerChromeVisibleGlitch.value = visible;
  });
}
