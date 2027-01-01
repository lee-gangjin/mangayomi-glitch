import 'package:material_ui/material_ui.dart';
import 'package:mangayomi/modules/widgets/tv_menu.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:shiori/shiori.dart';

Widget? tvDownloadMenuGlitch(
  BuildContext context, {
  required String tooltip,
  required Widget icon,
  required List<ShioriMenuItem?> items,
}) {
  if (!isTv) return null;
  final actions = items
      .whereType<ShioriMenuItem>()
      .where((i) => i.enabled)
      .toList();
  return IconButton(
    tooltip: tooltip,
    icon: icon,
    onPressed: actions.isEmpty
        ? null
        : () async {
            final picked = await showTvMenu(
              context,
              title: tooltip,
              options: [
                for (final item in actions)
                  TvMenuOption(
                    item.label,
                    icon: item.icon,
                    selected: item.checked == true,
                  ),
              ],
            );
            if (picked != null && context.mounted) actions[picked].onSelected();
          },
  );
}
