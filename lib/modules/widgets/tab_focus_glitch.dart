import 'package:material_ui/material_ui.dart';
import 'package:mangayomi/utils/platform_utils.dart';

void Function(bool, int)? tabFocusSelectsGlitch(TabController controller) =>
    isTv
    ? (focused, index) {
        if (focused && controller.index != index) controller.animateTo(index);
      }
    : null;
