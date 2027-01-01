import 'package:mangayomi/utils/duo_glitch.dart';
import 'package:mangayomi/utils/duo_reserved_regions_glitch.dart';
import 'package:mangayomi/utils/system_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

EdgeInsets playerTopInsetsGlitch(BuildContext context, bool isDesktop) {
  if (!DuoGlitch.current) {
    return EdgeInsets.only(
      top: isDesktop ? 0 : MediaQuery.viewPaddingOf(context).top,
    );
  }
  return EdgeInsets.only(
    right: duoStatusRightGlitch(MediaQuery.sizeOf(context)),
  );
}

Widget playerTopChromeGlitch(BuildContext context, WidgetBuilder builder) {
  if (!DuoGlitch.current) return builder(context);
  return ValueListenableBuilder<List<Rect>>(
    valueListenable: DuoReservedRegionsGlitch.regions,
    builder: (context, _, _) => ShioriChromeBand(
      height: duoBarHeightGlitch(MediaQuery.sizeOf(context)) ?? kToolbarHeight,
      child: builder(context),
    ),
  );
}

void showPlayerStatusGlitch() {
  if (DuoGlitch.current) restoreSystemUI();
}
