import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:shiori/shiori.dart';
import 'package:mangayomi/modules/main_view/duo_system_bar_glitch.dart';
import 'package:mangayomi/providers/chrome_options_glitch.dart';
import 'package:mangayomi/utils/locale_glitch.dart';
import 'package:mangayomi/utils/toast_glitch.dart';
import 'package:mangayomi/utils/toast_leading_glitch.dart';
import 'package:mangayomi/modules/main_view/main_screen.dart';
import 'package:mangayomi/modules/main_view/nav_actions.dart';
import 'package:mangayomi/modules/main_view/nav_groups.dart';
import 'package:mangayomi/modules/main_view/widgets/mobile_bottom_navigation.dart';
import 'package:mangayomi/modules/main_view/widgets/nav_destination_builders.dart';
import 'package:mangayomi/providers/floating_navigation_bar_state_provider.dart';
import 'package:mangayomi/providers/reader_state_provider.dart';
import 'package:mangayomi/router/router.dart';
import 'package:mangayomi/utils/extensions/build_context_extensions.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:material_ui/material_ui.dart';

const _readingScreens = {
  '/mangaReaderView',
  '/animePlayerView',
  '/novelReaderView',
};
const _hero = 'glitch-bottom-menu';

String? _tabGlitch(GoRouter router) {
  final first = router.routerDelegate.currentConfiguration.matches.firstOrNull;
  return first is ShellRouteMatch
      ? first.matches.lastOrNull?.matchedLocation
      : first?.matchedLocation;
}

String? _pathGlitch(String? location) =>
    location == null ? null : Uri.parse(location).path;

bool get menuAlwaysGlitch => !isTv && ChromeOptionGlitch.menuAlways.current;

class BottomMenuShellGlitch extends ConsumerWidget {
  const BottomMenuShellGlitch({
    super.key,
    required this.location,
    required this.child,
  });

  final String? location;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final path = _pathGlitch(location);
    final tab =
        path == null || ref.watch(navigationOrderStateProvider).contains(path);
    final always =
        !isTv && chromeOptionGlitch(ref, ChromeOptionGlitch.menuAlways);
    return Hero(
      tag: _hero,
      transitionOnUserGestures: true,
      child: BottomMenuSizeGlitch(
        shown: always ? !_readingScreens.contains(path) : tab,
        child: child,
      ),
    );
  }
}

Widget menuPageGlitch(Object? child) =>
    child is MainScreen ? child : MenuPageGlitch(child: child as Widget);

class MenuPageGlitch extends StatefulWidget {
  const MenuPageGlitch({super.key, required this.child});

  final Widget child;

  @override
  State<MenuPageGlitch> createState() => _MenuPageGlitchState();
}

class _MenuPageGlitchState extends State<MenuPageGlitch> {
  final _page = GlobalKey();

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: ChromeOptionGlitch.changes,
    builder: (context, _, _) {
      final page = KeyedSubtree(key: _page, child: widget.child);
      return menuAlwaysGlitch
          ? Consumer(builder: (context, ref, _) => _menu(context, ref, page))
          : page;
    },
  );

  Widget _menu(BuildContext context, WidgetRef ref, Widget page) {
    final floating = shouldUseFloatingNav(
      enabled: ref.watch(floatingNavigationBarStateProvider),
    );
    final path = GoRouterState.of(context).uri.path;
    if (_readingScreens.contains(path) ||
        ref.watch(navigationOrderStateProvider).contains(path) ||
        context.prefersNavRail(useFloatingNav: floating) ||
        DuoSystemBarGlitch.vertical) {
      return page;
    }
    final hidden = ref.watch(hideItemsStateProvider);
    var dest = ref
        .watch(navigationOrderStateProvider)
        .where((route) => !hidden.contains(route))
        .toList();
    final router = ref.read(routerProvider);
    final shell = _tabGlitch(router);
    var tab = shell;
    if (ref.watch(navGroupingProvider)) {
      dest = groupDestinations(dest);
      final group = NavGroup.of(tab);
      if (group != null && dest.contains(group)) tab = group;
    } else if (ref.watch(mergeLibraryNavMobileStateProvider)) {
      final library = dest.indexWhere(libLocationRegex.hasMatch);
      dest.removeWhere(libLocationRegex.hasMatch);
      if (library >= 0) dest.insert(library, '_enableLibSwitch');
      if (libLocationRegex.hasMatch(tab ?? '')) tab = '_enableLibSwitch';
    }
    final reading = _readingScreens.contains(
      _pathGlitch(ref.watch(routerCurrentLocationStateProvider)),
    );
    return Scaffold(
      resizeToAvoidBottomInset: false,
      body: page,
      bottomNavigationBar: MediaQuery.viewInsetsOf(context).bottom > 0
          ? null
          : Hero(
              tag: _hero,
              transitionOnUserGestures: true,
              child: BottomMenuSizeGlitch(
                shown: !reading,
                child: MainMobileBottomNavigation(
                  isLongPressed: false,
                  location: null,
                  currentIndex: math.max(0, dest.indexOf(tab ?? '')),
                  dest: dest,
                  route: router,
                  ref: ref,
                  useFloatingNav: floating,
                  buildNavigationWidgetsMobile:
                      NavDestinationBuilders().buildNavigationWidgetsMobile,
                  onDestinationSelected: (destination) => openNavDestination(
                    context,
                    ref,
                    destination == '_enableLibSwitch'
                        ? (libLocationRegex.hasMatch(shell ?? '')
                              ? shell!
                              : ref
                                    .read(navigationOrderStateProvider)
                                    .firstWhere(
                                      (route) =>
                                          libLocationRegex.hasMatch(route) &&
                                          !hidden.contains(route),
                                    ))
                        : destination,
                    isDoubleTap: false,
                  ),
                ),
              ),
            ),
    );
  }
}

class ChromeOptionTileGlitch extends ConsumerWidget {
  const ChromeOptionTileGlitch(this.option, {super.key});

  final ChromeOptionGlitch option;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = chromeOptionProviderGlitch(option);
    final setting = ref.watch(provider);
    return ShioriSwitchRow(
      key: ValueKey(option.file),
      title: option.title(context.koGlitch),
      value: setting.asData?.value ?? false,
      onChanged: !setting.hasValue
          ? null
          : (value) async {
              try {
                await ref.read(provider.notifier).set(value);
              } catch (_) {
                if (context.mounted) toastSaveFailedGlitch(context);
              }
            },
    );
  }
}
