import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:mangayomi/glitch/modules/main_view/duo_system_bar_glitch.dart';
import 'package:mangayomi/glitch/modules/manga/reader/fit_resize_glitch.dart';
import 'package:mangayomi/glitch/modules/manga/reader/upscale_limit_glitch.dart';
import 'package:mangayomi/glitch/providers/neural_engine_glitch.dart';
import 'package:mangayomi/glitch/providers/ocr_preload_setting_glitch.dart';
import 'package:mangayomi/glitch/providers/player_input_glitch.dart';
import 'package:mangayomi/glitch/providers/seek_hide_glitch.dart';
import 'package:mangayomi/glitch/providers/back_dead_zone_glitch.dart';
import 'package:mangayomi/glitch/providers/skip_chapter_page_glitch.dart';
import 'package:mangayomi/glitch/services/custom_fonts_glitch.dart';
import 'package:mangayomi/glitch/services/desktop_update_glitch.dart';
import 'package:mangayomi/glitch/services/http/cloudflare_headers_glitch.dart';
import 'package:mangayomi/glitch/services/novel_defaults_glitch.dart';
import 'package:mangayomi/glitch/services/page_turn_glitch.dart';
import 'package:mangayomi/glitch/services/upscale/remote_upscale_glitch.dart';
import 'package:mangayomi/services/isolate_service.dart';

void postLaunchGlitch() {
  WidgetsBinding.instance.addPostFrameCallback((_) {
    unawaited(acknowledgeDesktopUpdateGlitch());
    unawaited(getIsolateService.warmUpGlitch());
    unawaited(NovelDefaultsGlitch.load());
    unawaited(webviewAgentGlitch.load());
    unawaited(PageTurnGlitch.load());
    unawaited(UpscaleLimitGlitch.load());
    unawaited(FitResizeGlitch.load());
    unawaited(SkipChapterPageGlitch.load());
    unawaited(BackDeadZoneGlitch.load());
    unawaited(SeekHideGlitch.load());
    unawaited(PlayerInputGlitch.load());
    unawaited(CustomFontsGlitch.load());
    unawaited(DuoSystemBarGlitch.load());
    unawaited(NeuralEngineGlitch.load());
    unawaited(
      RemoteUpscaleConfigStoreGlitch.read().then<void>(
        (_) {},
        onError: (Object _) {},
      ),
    );
    unawaited(deviceOcrPreloadGlitch());
  });
}
