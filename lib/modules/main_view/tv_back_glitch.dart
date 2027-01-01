import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

class TvBackKeysGlitch extends StatelessWidget {
  const TvBackKeysGlitch({
    super.key,
    required this.onBack,
    required this.child,
  });
  final bool Function() onBack;
  final Widget child;

  @override
  Widget build(BuildContext context) => BackButtonListener(
    onBackButtonPressed: () async => onBack(),
    child: Focus(
      canRequestFocus: false,
      onKeyEvent: (_, event) {
        if (event is KeyDownEvent &&
            const [
              LogicalKeyboardKey.goBack,
              LogicalKeyboardKey.browserBack,
              LogicalKeyboardKey.escape,
              LogicalKeyboardKey.gameButtonB,
            ].contains(event.logicalKey) &&
            onBack()) {
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: child,
    ),
  );
}

class TvBackGlitch extends StatelessWidget {
  const TvBackGlitch({
    super.key,
    required this.library,
    this.keys = true,
    required this.child,
  });
  final String? library;
  final bool keys;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    bool back() {
      final router = GoRouter.of(context);
      final location = router.routeInformationProvider.value.uri.path;
      if (library == null || router.canPop() || location == library) {
        return false;
      }
      router.go(library!);
      return true;
    }

    if (!keys) {
      return BackButtonListener(
        onBackButtonPressed: () async => back(),
        child: child,
      );
    }
    return TvBackKeysGlitch(onBack: back, child: child);
  }
}
