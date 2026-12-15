// shiori-file: reader gesture settling and boundary transitions use physical page timings

import 'package:flutter/widgets.dart';
import 'package:shiori/shiori.dart';
import 'package:mangayomi/glitch/modules/reader_common/page_physics_glitch.dart';
import 'package:mangayomi/modules/reader_common/utils/reader_motion.dart';

import 'page_curl_glitch.dart';

export 'package:mangayomi/glitch/modules/reader_common/page_physics_glitch.dart';

class GlitchReaderMotion {
  GlitchReaderMotion._();

  static const Duration pageTurnDuration = ShioriMotion.readerTurn;
  static const Curve pageTurnCurve = ShioriMotion.readerCurve;

  static ScrollPhysics pagePhysics({
    required bool zoomed,
    bool curl = false,
    bool instant = false,
  }) {
    if (zoomed) return const NeverScrollableScrollPhysics();
    return GlitchSmoothPagePhysics(curl: curl, instant: instant);
  }

  static void turnPage(
    PageController controller,
    int index, {
    required bool animate,
  }) {
    if (!controller.hasClients) return;
    if (!animate) return controller.jumpToPage(index);
    if (PageCurlGlitch.turn(controller, index)) return;
    final position = controller.position;
    final duration = ReaderMotion.settle(
      distance:
          (index - (controller.page ?? index)) * position.viewportDimension,
      extent: position.viewportDimension,
    );
    if (duration == Duration.zero) return;
    controller.animateToPage(
      index,
      duration: duration,
      curve: ReaderMotion.quinticOut,
    );
  }
}
