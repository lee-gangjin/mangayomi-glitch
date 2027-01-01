import 'package:mangayomi/providers/always_show_bars_glitch.dart';
import 'package:mangayomi/utils/system_ui.dart';

void updateNovelMenuSystemUiGlitch({
  required bool fullScreenReader,
  required bool menuVisible,
}) {
  if (!fullScreenReader) return;
  if (menuVisible) {
    restoreSystemUI();
  } else {
    hideSystemBarsGlitch(SystemBarsSurfaceGlitch.novel);
  }
}
