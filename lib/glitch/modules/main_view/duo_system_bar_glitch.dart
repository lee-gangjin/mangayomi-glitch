import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:shiori/shiori.dart';
import 'package:mangayomi/glitch/modules/main_view/duo_chrome_glitch.dart';
import 'package:mangayomi/glitch/modules/main_view/duo_glass_glitch.dart';
import 'package:mangayomi/glitch/utils/duo_glitch.dart';
import 'package:mangayomi/glitch/utils/locale_glitch.dart';
import 'package:mangayomi/modules/main_view/nav_actions.dart';
import 'package:mangayomi/modules/main_view/widgets/nav_destination_builders.dart';
import 'package:mangayomi/router/router.dart';
import 'package:material_ui/material_ui.dart';

class DuoSystemBarGlitch {
  DuoSystemBarGlitch._();

  static const channel = MethodChannel('glitch/duo_system_bar');
  static final edge = ValueNotifier<int>(0);
  static ValueChanged<int>? onTab;
  static VoidCallback? onBack;
  static ValueChanged<int>? onTurn;
  static String? _last;
  static Size? _size;
  static Future<void>? _loading;
  static int _revision = 0;

  static bool get vertical => edge.value != 0;

  static Future<void> load() => _loading ??= () async {
    channel.setMethodCallHandler(handle);
    await refresh();
  }();

  static Future<void> refresh([Size? size]) async {
    if (size != null && size == _size) return;
    _size = size;
    final revision = ++_revision;
    try {
      final value = await channel.invokeMethod<int>('supported') ?? 0;
      if (revision == _revision) edge.value = value;
    } catch (_) {
      if (revision == _revision) edge.value = 0;
    }
  }

  static Future<void> handle(MethodCall call) async {
    switch (call.method) {
      case 'tab':
        onTab?.call(call.arguments as int);
      case 'back':
        onBack?.call();
      case 'turn':
        onTurn?.call(call.arguments as int);
      case 'edge':
        _revision++;
        edge.value = call.arguments as int;
    }
  }

  static void sync(Map<String, Object?>? state, {bool restore = false}) {
    final key = state == null ? '' : jsonEncode(state);
    if (key == _last) return;
    _last = key;
    unawaited(
      channel
          .invokeMethod<void>(
            'update',
            restore && state != null ? {...state, 'restore': true} : state,
          )
          .catchError((Object _) {}),
    );
  }

  static void reset() {
    _revision++;
    _last = null;
    _size = null;
  }

  static Map<String, Object?> state({
    required List<DuoGlassTabGlitch> items,
    required int selected,
    bool back = false,
    List<String> turns = const [],
  }) => {
    'items': [for (final item in items) item.toMap()],
    'selected': selected,
    'iconSize': ShioriIconSize.large.value,
    'back': back,
    'backCode': duoBackCodeGlitch,
    'turns': turns,
    'turnCodes': duoTurnCodesGlitch,
  };
}

void duoSystemBarSyncGlitch(
  BuildContext context,
  WidgetRef ref,
  String location, {
  bool restore = false,
}) {
  final (dest, index) = duoDestinationsGlitch(ref, location);
  final destinations = NavDestinationBuilders().buildNavigationWidgetsDesktop(
    ref,
    dest,
    context,
  );
  final router = ref.read(routerProvider);
  DuoSystemBarGlitch.onBack = router.pop;
  DuoSystemBarGlitch.onTab = (i) {
    if (i < 0 || i >= dest.length) return;
    openNavDestination(
      navigatorKey.currentContext ?? context,
      ref,
      dest[i],
      isDoubleTap: false,
    );
  };
  DuoSystemBarGlitch.sync(
    DuoSystemBarGlitch.state(
      items: [
        for (final d in destinations)
          DuoGlassTabGlitch(
            code: duoGlassCodeGlitch(d.icon),
            label: duoLabelTextGlitch(d.label),
          ),
      ],
      selected: index,
      back: canPopGlitch(router.routerDelegate.currentConfiguration),
    ),
    restore: restore,
  );
}

Widget duoSystemBarReaderGlitch(
  GoRouter router,
  Widget child, {
  bool active = true,
}) {
  DuoSystemBarGlitch.onBack = router.pop;
  return ValueListenableBuilder(
    valueListenable: readerChromeVisibleGlitch,
    builder: (context, visible, _) {
      if (!active) return child;
      DuoSystemBarGlitch.sync(
        DuoSystemBarGlitch.state(
          items: const [],
          selected: -1,
          back:
              visible &&
              canPopGlitch(router.routerDelegate.currentConfiguration),
        ),
      );
      return child;
    },
  );
}

void duoReaderActGlitch(int index) => index > 1
    ? DuoReaderTurnGlitch.menu?.call()
    : DuoReaderTurnGlitch.turn?.call(index == 1);

Widget duoSystemBarTurnsGlitch(
  BuildContext context,
  GoRouter router,
  Widget child,
) {
  DuoSystemBarGlitch.onBack = router.pop;
  DuoSystemBarGlitch.onTurn = duoReaderActGlitch;
  DuoSystemBarGlitch.sync(
    DuoSystemBarGlitch.state(
      items: const [],
      selected: -1,
      back: canPopGlitch(router.routerDelegate.currentConfiguration),
      turns: duoTurnLabelsGlitch(context.koGlitch),
    ),
  );
  return duoSystemBarPageGlitch(context, child);
}

Widget duoSystemBarPageGlitch(
  BuildContext context,
  Widget child, {
  double? right,
  bool reading = false,
}) {
  final data = MediaQuery.of(context);
  if (!DuoSystemBarGlitch.vertical) return child;
  return ColoredBox(
    color: Theme.of(context).scaffoldBackgroundColor,
    child: Padding(
      padding: EdgeInsets.only(
        right: reading ? 0 : right ?? data.padding.right,
      ),
      child: MediaQuery(
        data: reading
            ? data
            : data.copyWith(
                padding: data.padding.copyWith(top: 0, right: 0),
                viewPadding: data.viewPadding.copyWith(top: 0, right: 0),
              ),
        child: child,
      ),
    ),
  );
}
