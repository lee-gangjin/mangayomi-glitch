import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/modules/manga/reader/widgets/both_edges_navigation_glitch.dart';

class TapLayoutRowGlitch extends StatelessWidget {
  const TapLayoutRowGlitch({
    super.key,
    required this.value,
    required this.onChanged,
    this.includeDisabled = true,
  });

  final int value;
  final ValueChanged<int> onChanged;
  final bool includeDisabled;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return ShioriValueRow<int>(
      title: l10n.navigation_layout,
      value: value,
      options: [
        ShioriChoice(0, l10n.nav_layout_default),
        ShioriChoice(1, l10n.nav_layout_l_shaped),
        ShioriChoice(2, l10n.nav_layout_kindle),
        ShioriChoice(3, l10n.nav_layout_edge),
        ShioriChoice(4, l10n.nav_layout_right_and_left),
        if (includeDisabled) ShioriChoice(5, l10n.nav_layout_disabled),
        ShioriChoice(
          bothEdgesNavigationGlitch,
          bothEdgesNavigationLabelGlitch(context),
        ),
      ],
      onChanged: onChanged,
    );
  }
}
