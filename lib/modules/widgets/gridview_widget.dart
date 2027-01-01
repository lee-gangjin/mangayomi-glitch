import 'package:mangayomi/providers/grid_extent_glitch.dart'; // GLITCH
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';
import 'package:mangayomi/utils/platform_utils.dart';

class GridViewWidget extends StatelessWidget {
  final ScrollController? controller;
  final int? itemCount;
  final bool reverse;
  final double? childAspectRatio;
  final Widget? Function(BuildContext, int) itemBuilder;
  final int? gridSize;
  const GridViewWidget({
    super.key,
    this.controller,
    required this.itemCount,
    required this.itemBuilder,
    this.reverse = false,
    this.childAspectRatio = 0.69,
    this.gridSize,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      color: context.shiori.color.ink0,
      child: GridView.builder(
        // Grid spacing defaults to zero, so covers sat flush against each other
        // and the grid ran to the screen edges. On TV the focused cover scales
        // up, and with no gap it had nowhere to grow: give it room, and keep
        // the edge columns off the panel edge.
        padding:
            (isTv
                    ? const EdgeInsets.fromLTRB(
                        ShioriSpace.s12,
                        ShioriSpace.s12,
                        ShioriSpace.s12,
                        ShioriSpace.s12,
                      )
                    : const EdgeInsets.only(top: ShioriSpace.s12))
                .add(pageBottomInsets(context)),
        controller: controller,
        scrollCacheExtent: const ScrollCacheExtent.pixels(600), // GLITCH
        gridDelegate: (gridSize == null || gridSize == 0)
            ? SliverGridDelegateWithMaxCrossAxisExtent(
                childAspectRatio: childAspectRatio!,
                // Denser default on TV: from across a room 220px covers show
                // only ~4 huge tiles; 150 gives more, smaller covers.
                maxCrossAxisExtent: isTv ? 150 : GridExtentGlitch.of(context), // GLITCH
                crossAxisSpacing: isTv ? 10 : 0,
                mainAxisSpacing: isTv ? 10 : 0,
              )
            : SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: gridSize!,
                childAspectRatio: childAspectRatio!,
                crossAxisSpacing: isTv ? 10 : 0,
                mainAxisSpacing: isTv ? 10 : 0,
              ),
        itemCount: itemCount,
        itemBuilder: itemBuilder,
      ),
    );
  }
}
