import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:mangayomi/glitch/modules/main_view/duo_glass_glitch.dart';
import 'package:mangayomi/glitch/modules/main_view/duo_system_bar_glitch.dart';
import 'package:mangayomi/glitch/providers/chrome_options_glitch.dart';
import 'package:mangayomi/glitch/utils/duo_glitch.dart';
import 'package:mangayomi/glitch/utils/locale_glitch.dart';
import 'package:mangayomi/glitch/utils/duo_reserved_regions_glitch.dart';
import 'package:mangayomi/modules/main_view/nav_actions.dart';
import 'package:mangayomi/modules/main_view/nav_groups.dart';
import 'package:mangayomi/modules/main_view/widgets/nav_destination_builders.dart';
import 'package:mangayomi/providers/reader_state_provider.dart';
import 'package:mangayomi/router/router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

double duoBackTopGlitch(BuildContext context, List<Rect> regions) {
  final size = MediaQuery.sizeOf(context);
  final center = size.width - ShioriLayout.columnCenter;
  final halfTarget = context.shiori.density.minTarget / 2;
  var top = math.max(
    duoFoldedGlitch(size)
        ? ShioriLayout.foldedBackTop
        : kToolbarHeight + ShioriSpace.s16,
    MediaQuery.viewPaddingOf(context).top,
  );
  for (final region in regions) {
    if (region.left < center + halfTarget &&
        region.right > center - halfTarget &&
        region.bottom.isFinite) {
      top = math.max(top, region.bottom + ShioriSpace.s8);
    }
  }
  return top;
}

double duoRailWidthGlitch(BuildContext context, [double? right]) => math.max(
  ShioriLayout.columnCenter +
      context.shiori.density.minTarget / 2 +
      ShioriSpace.s4,
  right ?? MediaQuery.paddingOf(context).right,
);

double duoRailMarginGlitch(double width) =>
    math.max(0.0, 2 * ShioriLayout.columnCenter - width);

String duoLabelTextGlitch(Widget label) => switch (label) {
  Text(:final data?) => data,
  Padding(:final child?) => duoLabelTextGlitch(child),
  _ => '',
};

bool canPopGlitch(RouteMatchList configuration) =>
    configuration.matches.length > 1 ||
    configuration.matches.lastOrNull is ImperativeRouteMatch;

class RailTapGlitch {
  RailTapGlitch._();

  static String? _last;
  static DateTime? _at;

  static bool hit(String destination, [DateTime? now]) {
    now ??= DateTime.now();
    final again = isNavDoubleTap(destination, _last, _at, now);
    _last = again ? null : destination;
    _at = again ? null : now;
    return again;
  }
}

const _pagedScreens = {'/mangaReaderView', '/novelReaderView'};
const _readingScreens = {..._pagedScreens, '/animePlayerView'};

class DuoChromeGlitch extends ConsumerWidget {
  const DuoChromeGlitch({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!DuoGlitch.current) return child;
    final folded = duoRailGlitch(MediaQuery.sizeOf(context));
    final router = ref.read(routerProvider);
    unawaited(DuoSystemBarGlitch.refresh(MediaQuery.sizeOf(context)));
    return ValueListenableBuilder(
      valueListenable: DuoSystemBarGlitch.edge,
      builder: (context, _, _) =>
          _duoChromeGlitch(context, ref, folded, router),
    );
  }

  Widget _duoChromeGlitch(
    BuildContext context,
    WidgetRef ref,
    bool folded,
    GoRouter router,
  ) {
    return Overlay.wrap(
      child: _RouteWatchGlitch(
        router: router,
        builder: (context, watch) {
          final size = MediaQuery.sizeOf(context);
          final location = watch.location(size);
          final reading = _readingScreens.contains(location);
          if (!reading) syncReaderChromeGlitch(false);
          final turns =
              _pagedScreens.contains(location) &&
              chromeOptionGlitch(ref, ChromeOptionGlitch.duoReaderRail) &&
              duoFoldedGlitch(size);
          if (DuoSystemBarGlitch.vertical) {
            if (turns) return duoSystemBarTurnsGlitch(context, router, child);
            if (!reading) {
              duoSystemBarSyncGlitch(
                context,
                ref,
                location,
                restore: watch._restoring,
              );
            }
            return duoSystemBarReaderGlitch(
              router,
              duoSystemBarPageGlitch(
                context,
                child,
                right: watch.right,
                reading: reading,
              ),
              active: reading && watch._reader?.isActive != false,
            );
          }
          DuoSystemBarGlitch.sync(null);
          final shown = folded && (!reading || turns);
          final width = duoRailWidthGlitch(context, watch.right);
          final margin = duoRailMarginGlitch(width);
          return ValueListenableBuilder(
            valueListenable: DuoReservedRegionsGlitch.regions,
            builder: (context, regions, _) {
              final backTop = duoBackTopGlitch(context, regions);
              return ColoredBox(
                color: Theme.of(context).scaffoldBackgroundColor,
                child: Row(
                  textDirection: TextDirection.rtl,
                  children: [
                    SizedBox(
                      width: shown ? width : 0,
                      child: shown
                          ? Padding(
                              padding: EdgeInsets.only(right: margin),
                              child: _DuoRailGlitch(
                                location: location,
                                turns: turns,
                                width: width - margin,
                                margin: margin,
                                backTop: backTop,
                              ),
                            )
                          : null,
                    ),
                    Expanded(
                      child: Stack(
                        children: [
                          _DuoPageGlitch(
                            shown: shown,
                            reading: reading,
                            child: child,
                          ),
                          if (folded && reading && !turns)
                            ShioriStatusColumn(
                              visible: readerChromeVisibleGlitch,
                              backTop: backTop,
                              canPop: canPopGlitch(
                                router.routerDelegate.currentConfiguration,
                              ),
                              onBack: router.pop,
                              backingKey: const ValueKey('duo-reader-status'),
                              backButtonKey: const ValueKey('duo-back'),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            },
          );
        },
      ),
    );
  }
}

class DuoLeavingPageGlitch extends StatefulWidget {
  const DuoLeavingPageGlitch({super.key, required this.child});

  final Widget child;

  @override
  State<DuoLeavingPageGlitch> createState() => _DuoLeavingPageGlitchState();
}

class _DuoLeavingPageGlitchState extends State<DuoLeavingPageGlitch> {
  BoxConstraints? _box;
  MediaQueryData? _media;

  @override
  Widget build(BuildContext context) {
    if (!DuoGlitch.current) return widget.child;
    final route = ModalRoute.of(context);
    final watch = context.findAncestorStateOfType<_RouteWatchGlitchState>();
    if (route != null && route.isCurrent) watch?.track(route);
    final leaving =
        route?.isActive == false || (watch?.covered(route) ?? false);
    final live = MediaQuery.of(context);
    final media = leaving ? _media ?? live : _media = live;
    return LayoutBuilder(
      builder: (context, constraints) {
        final box = leaving ? _box ?? constraints : _box = constraints;
        return OverflowBox(
          alignment: Alignment.topLeft,
          minWidth: box.minWidth,
          maxWidth: box.maxWidth,
          minHeight: box.minHeight,
          maxHeight: box.maxHeight,
          child: MediaQuery(data: media, child: widget.child),
        );
      },
    );
  }
}

double duoColumnBottomGlitch(BuildContext context) =>
    MediaQuery.paddingOf(context).bottom + ShioriSpace.s4;

String locationGlitch(GoRouter router) {
  final configuration = router.routerDelegate.currentConfiguration;
  final last = configuration.matches.lastOrNull;
  if (last == null) return router.routeInformationProvider.value.uri.toString();
  return (last is ImperativeRouteMatch ? last.matches : configuration).uri
      .toString();
}

class _RouteWatchGlitch extends StatefulWidget {
  const _RouteWatchGlitch({required this.router, required this.builder});

  final GoRouter router;
  final Widget Function(BuildContext, _RouteWatchGlitchState) builder;

  @override
  State<_RouteWatchGlitch> createState() => _RouteWatchGlitchState();
}

class _RouteWatchGlitchState extends State<_RouteWatchGlitch> {
  bool _scheduled = false;
  ModalRoute<dynamic>? _reader;
  (Size, int)? _geometry;
  int _revision = 0;
  double? _right;
  double? get right => _restoring ? _right : null;
  bool _restoring = false;

  void track(ModalRoute<dynamic> route) {
    final router = widget.router;
    final size = _geometry!.$1;
    final page = route.settings;
    final matches = router.routerDelegate.currentConfiguration.matches;
    if (_reader == route ||
        !duoFoldedGlitch(size) ||
        duoReaderRailGlitch(size) ||
        locationGlitch(router) != '/mangaReaderView' ||
        page is! Page ||
        page.key != matches.lastOrNull?.pageKey) {
      return;
    }
    final revision = ++_revision;
    _reader = route;
    _restoring = false;
    route.completed.then((_) {
      if (!mounted || _reader != route || revision != _revision) return;
      setState(() {
        _reader = null;
        _restoring = !_readingScreens.contains(locationGlitch(widget.router));
      });
    });
  }

  bool covered(ModalRoute<dynamic>? route) =>
      _reader != null &&
      route != _reader &&
      (_reader!.isCurrent || !_reader!.isActive);

  String location(Size size) {
    final geometry = (size, DuoSystemBarGlitch.edge.value);
    if (_geometry != geometry) {
      _revision++;
      _geometry = geometry;
      _reader = null;
      _restoring = false;
      _right = null;
    }
    final current = locationGlitch(widget.router);
    if (_reader != null && duoReaderRailGlitch(size)) {
      _reader = null;
      _revision++;
    }
    if (_reader?.isActive == false && !_readingScreens.contains(current)) {
      return '/mangaReaderView';
    }
    if (!_readingScreens.contains(current) && _reader == null) {
      final live = MediaQuery.paddingOf(context).right;
      if (!_restoring) _right = live;
    }
    return current;
  }

  @override
  void initState() {
    super.initState();
    DuoReservedRegionsGlitch.refresh();
    widget.router.routerDelegate.addListener(_changed);
    widget.router.routeInformationProvider.addListener(_changed);
  }

  @override
  void dispose() {
    widget.router.routerDelegate.removeListener(_changed);
    widget.router.routeInformationProvider.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (_scheduled) return;
    _scheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      if (mounted) setState(() {});
    });
  }

  @override
  Widget build(BuildContext context) {
    final chrome = widget.builder(context, this);
    if (_restoring &&
        (_right == null || _right == MediaQuery.paddingOf(context).right)) {
      _restoring = false;
    }
    return chrome;
  }
}

class _DuoRailGlitch extends ConsumerWidget {
  const _DuoRailGlitch({
    required this.location,
    required this.turns,
    required this.width,
    required this.margin,
    required this.backTop,
  });

  final String location;
  final bool turns;
  final double width;
  final double margin;
  final double backTop;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ko = context.koGlitch;
    final router = ref.read(routerProvider);
    final (dest, index) = duoDestinationsGlitch(ref, location);
    final destinations = NavDestinationBuilders().buildNavigationWidgetsDesktop(
      ref,
      dest,
      context,
    );
    final canPop = canPopGlitch(router.routerDelegate.currentConfiguration);
    return SizedBox(
      width: width,
      child: AnimatedPadding(
        duration: ShioriMotion.of(context, ShioriMotion.standard),
        curve: ShioriMotion.standardCurve,
        padding: EdgeInsets.only(
          top: backTop,
          bottom: duoColumnBottomGlitch(context),
        ),
        child: Column(
          children: [
            if (canPop)
              Padding(
                padding: const EdgeInsets.only(bottom: ShioriSpace.s16),
                child: ShioriRoundBack(
                  buttonKey: const ValueKey('duo-back'),
                  onPressed: router.pop,
                ),
              ),
            Expanded(
              child: Align(
                alignment: turns ? Alignment.topCenter : Alignment.bottomCenter,
                child: SingleChildScrollView(
                  child: ShioriTabCapsule(
                    key: const ValueKey('duo-tabs'),
                    selectedIndex: turns ? -1 : index,
                    items: [
                      if (turns)
                        for (final i in [0, 1]) _turnItem(ko, i)
                      else
                        for (final (i, d) in destinations.indexed)
                          ShioriCapsuleItem(
                            icon: d.icon,
                            selectedIcon: d.selectedIcon,
                            tooltip: duoLabelTextGlitch(d.label),
                            onPressed: () => openNavDestination(
                              navigatorKey.currentContext ?? context,
                              ref,
                              dest[i],
                              isDoubleTap: RailTapGlitch.hit(dest[i]),
                            ),
                          ),
                    ],
                  ),
                ),
              ),
            ),
            if (turns)
              ShioriTabCapsule(
                key: const ValueKey('duo-reader-menu'),
                selectedIndex: -1,
                items: [_turnItem(ko, 2)],
              ),
          ],
        ),
      ),
    );
  }

  ShioriCapsuleItem _turnItem(bool ko, int index) => ShioriCapsuleItem(
    icon: Icon(duoTurnIconsGlitch[index]),
    selectedIcon: const SizedBox.shrink(),
    tooltip: duoTurnLabelsGlitch(ko)[index],
    onPressed: () => duoReaderActGlitch(index),
  );
}

class _DuoPageGlitch extends StatelessWidget {
  const _DuoPageGlitch({
    required this.shown,
    required this.reading,
    required this.child,
  });

  final bool shown;
  final bool reading;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final data = MediaQuery.of(context);
    final height = reading ? null : duoBarHeightGlitch(data.size);
    if (height != null) {
      final theme = Theme.of(context);
      return MediaQuery(
        data: data.copyWith(padding: data.padding.copyWith(top: 0)),
        child: Theme(
          data: theme.copyWith(
            appBarTheme: theme.appBarTheme.copyWith(
              toolbarHeight: height,
              actionsPadding: EdgeInsets.only(
                right: duoStatusRightGlitch(data.size),
              ),
            ),
          ),
          child: child,
        ),
      );
    }
    return MediaQuery.removePadding(
      context: context,
      removeRight: shown,
      child: child,
    );
  }
}

(List<String>, int) duoDestinationsGlitch(WidgetRef ref, String location) {
  final hidden = ref.watch(hideItemsStateProvider);
  var dest = ref
      .watch(navigationOrderStateProvider)
      .where((route) => !hidden.contains(route))
      .toList();
  if (ref.watch(navGroupingProvider)) dest = groupDestinations(dest);
  final group = NavGroup.of(location);
  final index = dest.indexOf(
    group != null && dest.contains(group) ? group : location,
  );
  return (dest, index);
}
