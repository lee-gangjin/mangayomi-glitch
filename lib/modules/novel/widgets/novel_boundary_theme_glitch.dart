import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shiori/shiori.dart';
import 'package:mangayomi/modules/novel/widgets/novel_html_content.dart';
import 'package:mangayomi/providers/reader_state_provider.dart';

class NovelBoundaryThemeGlitch extends ConsumerWidget {
  const NovelBoundaryThemeGlitch({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final background = parseNovelColor(
      ref.watch(novelReaderThemeStateProvider),
      // shiori: reading background when no valid custom colour is set
      fallback: const Color(0xFF292832),
    );
    final foreground = ShioriColors.legibleOn(
      parseNovelColor(
        ref.watch(novelReaderTextColorStateProvider),
        fallback: ShioriColors.onFill(background),
      ),
      background,
    );
    final theme = Theme.of(context);
    final scheme = theme.colorScheme.copyWith(
      brightness: ShioriColors.onFill(background) == Colors.black
          ? Brightness.light
          : Brightness.dark,
      surface: background,
      surfaceContainer: background,
      surfaceContainerHigh: background,
      surfaceContainerHighest: background,
      onSurface: foreground,
      onSurfaceVariant: foreground,
    );
    return Theme(
      data: theme.copyWith(
        colorScheme: scheme,
        scaffoldBackgroundColor: background,
        extensions: [
          ...theme.extensions.values,
          context.shiori.copyWith(color: ShioriColors.fromScheme(scheme)),
        ],
      ),
      child: child,
    );
  }
}
