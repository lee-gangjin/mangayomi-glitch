import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:mangayomi/modules/main_view/duo_system_bar_glitch.dart';
import 'package:mangayomi/modules/manga/reader/upscale_limit_glitch.dart';
import 'package:mangayomi/providers/neural_engine_glitch.dart';
import 'package:mangayomi/providers/ocr_preload_setting_glitch.dart';
import 'package:mangayomi/providers/player_input_glitch.dart';
import 'package:mangayomi/providers/seek_hide_glitch.dart';
import 'package:mangayomi/providers/back_dead_zone_glitch.dart';
import 'package:mangayomi/providers/skip_chapter_page_glitch.dart';
import 'package:mangayomi/services/custom_fonts_glitch.dart';
import 'package:mangayomi/services/desktop_update_glitch.dart';
import 'package:mangayomi/services/http/cloudflare_headers_glitch.dart';
import 'package:mangayomi/services/novel_defaults_glitch.dart';
import 'package:mangayomi/services/page_turn_glitch.dart';
import 'package:mangayomi/services/upscale/remote_upscale_glitch.dart';

void postLaunchGlitch() {
  WidgetsBinding.instance.addPostFrameCallback((_) {
    unawaited(acknowledgeDesktopUpdateGlitch());
    unawaited(NovelDefaultsGlitch.load());
    unawaited(webviewAgentGlitch.load());
    unawaited(PageTurnGlitch.load());
    unawaited(UpscaleLimitGlitch.load());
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
