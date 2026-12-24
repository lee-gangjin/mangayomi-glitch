import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:mangayomi/glitch/providers/back_dead_zone_glitch.dart';
import 'package:mangayomi/glitch/utils/locale_glitch.dart';
import 'package:mangayomi/glitch/utils/toast_glitch.dart';
import 'package:mangayomi/router/router.dart' show routeChild, transitionPage;
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

export 'package:mangayomi/glitch/providers/back_dead_zone_glitch.dart';

GoRoute readerRouteGlitch<T>({
  required String name,
  required Widget Function(T extra) builder,
}) => GoRoute(
  path: '/$name',
  name: name,
  pageBuilder: (context, state) => readerPageGlitch(
    key: state.pageKey,
    child: routeChild<T>(route: name, builder: builder, extra: state.extra),
  ),
);

Page<dynamic> readerPageGlitch({
  required LocalKey key,
  required Widget child,
}) => _ReaderPageGlitch(
  key: key,
  child: (transitionPage(key: key, child: child) as MaterialPage).child,
);

class _ReaderPageGlitch extends MaterialPage<dynamic> {
  const _ReaderPageGlitch({super.key, required super.child});

  @override
  Route<dynamic> createRoute(BuildContext context) => _ReaderRouteGlitch(this);
}

class _ReaderRouteGlitch extends PageRoute<dynamic>
    with MaterialRouteTransitionMixin<dynamic> {
  _ReaderRouteGlitch(MaterialPage<dynamic> page) : super(settings: page);

  MaterialPage<dynamic> get _page => settings as MaterialPage<dynamic>;

  @override
  Widget buildContent(BuildContext context) => _page.child;

  @override
  bool get maintainState => _page.maintainState;

  @override
  bool get fullscreenDialog => _page.fullscreenDialog;

  @override
  bool get popGestureEnabled =>
      (defaultTargetPlatform != TargetPlatform.iOS ||
          BackDeadZoneGlitch.current > 0) &&
      super.popGestureEnabled;

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final width = BackDeadZoneGlitch.current.toDouble();
    if (width > 0 && defaultTargetPlatform == TargetPlatform.iOS) {
      final media = MediaQuery.of(context);
      return MediaQuery(
        data: media.copyWith(
          padding: media.padding.copyWith(
            left: max(width, media.padding.left),
            right: max(width, media.padding.right),
          ),
        ),
        child: Builder(
          builder: (context) => super.buildTransitions(
            context,
            animation,
            secondaryAnimation,
            MediaQuery(data: media, child: child),
          ),
        ),
      );
    }
    if (width > 0 && defaultTargetPlatform == TargetPlatform.android) {
      final insets = MediaQuery.systemGestureInsetsOf(context);
      Widget edge({double? left, double? right}) => Positioned(
        left: left,
        right: right,
        top: 0,
        bottom: 0,
        width: width,
        child: GestureDetector(
          behavior: HitTestBehavior.translucent,
          onHorizontalDragStart: (_) {},
        ),
      );
      child = Stack(
        fit: StackFit.passthrough,
        children: [
          child,
          if (insets.left > 0) edge(left: 0),
          if (insets.right > 0) edge(right: 0),
        ],
      );
    }
    return super.buildTransitions(
      context,
      animation,
      secondaryAnimation,
      child,
    );
  }
}

class BackDeadZoneTileGlitch extends ConsumerStatefulWidget {
  const BackDeadZoneTileGlitch({super.key});

  @override
  ConsumerState<BackDeadZoneTileGlitch> createState() => _BackDeadZoneState();
}

class _BackDeadZoneState extends ConsumerState<BackDeadZoneTileGlitch> {
  static const _values = BackDeadZoneGlitch.values;
  double? _drag;

  @override
  Widget build(BuildContext context) {
    final setting = ref.watch(backDeadZoneProviderGlitch);
    final index = _values.indexOf(setting.value ?? BackDeadZoneGlitch.fallback);
    return ShioriSliderRow(
      key: const ValueKey('glitch-back-dead-zone'),
      title: context.koGlitch ? '뒤로가기 데드존' : 'Back gesture dead zone',
      value: _drag ?? index.toDouble(),
      min: 0,
      max: _values.length - 1,
      divisions: _values.length - 1,
      valueLabel: (value) => '${_values[value.round()]}',
      onChanged: setting.hasValue
          ? (value) => setState(() => _drag = value)
          : null,
      onChangeEnd: (value) async {
        try {
          await ref
              .read(backDeadZoneProviderGlitch.notifier)
              .set(_values[value.round()]);
        } catch (_) {
          if (context.mounted) toastSaveFailedGlitch(context);
        } finally {
          if (mounted && _drag == value) setState(() => _drag = null);
        }
      },
    );
  }
}
