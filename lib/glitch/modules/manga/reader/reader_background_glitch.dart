import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';
import 'package:mangayomi/glitch/modules/manga/reader/adaptive_ground_glitch.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/modules/manga/reader/providers/color_filter_provider.dart';
import 'package:mangayomi/modules/manga/reader/widgets/color_filter_widget.dart';
import 'package:mangayomi/modules/more/settings/reader/reader_screen.dart';
import 'package:mangayomi/providers/reader_state_provider.dart';

Color readerBackgroundColorGlitch(
  BuildContext context,
  BackgroundColor color,
) => getBackgroundColor(color) ?? context.shiori.color.ink0;

Color readerGroundGlitch(BuildContext context, WidgetRef ref) {
  final adaptive = AdaptiveGroundGlitch.of(context);
  final filtered =
      buildReaderColorFilter(ref) != null ||
      ref.watch(customColorFilterStateProvider) != null;
  return (filtered ? null : adaptive) ??
      readerBackgroundColorGlitch(
        context,
        ref.watch(backgroundColorStateProvider),
      );
}

class ReaderGroundGlitch extends ConsumerWidget {
  const ReaderGroundGlitch({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      TweenAnimationBuilder<Color?>(
        tween: ColorTween(end: readerGroundGlitch(context, ref)),
        duration: ShioriMotion.enter,
        builder: (context, color, child) =>
            Material(color: color, child: child),
        child: child,
      );
}

class ReaderBackgroundGlitch extends ConsumerStatefulWidget {
  const ReaderBackgroundGlitch({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<ReaderBackgroundGlitch> createState() =>
      _ReaderBackgroundGlitchState();
}

class _ReaderBackgroundGlitchState
    extends ConsumerState<ReaderBackgroundGlitch> {
  ThemeData? _parentTheme;
  ThemeData? _readerTheme;
  Color? _background;

  @override
  Widget build(BuildContext context) {
    final background = readerGroundGlitch(context, ref);
    final theme = Theme.of(context);
    if (_parentTheme != theme || _background != background) {
      _parentTheme = theme;
      _background = background;
      final foreground = ShioriColors.onFill(background);
      final scheme = theme.colorScheme.copyWith(
        brightness: foreground == Colors.black
            ? Brightness.light
            : Brightness.dark,
        surface: background,
        surfaceContainer: background,
        surfaceContainerHigh: background,
        surfaceContainerHighest: background,
        onSurface: foreground,
        onSurfaceVariant: foreground,
      );
      _readerTheme = theme.copyWith(
        colorScheme: scheme,
        canvasColor: background,
        scaffoldBackgroundColor: background,
        textTheme: theme.textTheme.apply(
          bodyColor: foreground,
          displayColor: foreground,
        ),
        extensions: [
          ...theme.extensions.values,
          context.shiori.copyWith(color: ShioriColors.fromScheme(scheme)),
        ],
      );
    }
    return Theme(
      data: _readerTheme!,
      child: ReaderGroundGlitch(child: widget.child),
    );
  }
}
