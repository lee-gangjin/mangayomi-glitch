// GLITCH
import 'package:mangayomi/glitch/modules/more/settings/custom_fonts_screen_glitch.dart';
import 'package:mangayomi/glitch/modules/more/settings/general/widgets/novel_defaults_tile_glitch.dart';
import 'package:mangayomi/glitch/modules/more/settings/general/widgets/novel_tts_tiles_glitch.dart';
import 'package:mangayomi/glitch/modules/more/settings/general/widgets/tts_engine_tile_glitch.dart';
import 'package:mangayomi/glitch/providers/tts_engine_glitch.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/modules/novel/tts/novel_tts_service.dart';
import 'package:mangayomi/modules/novel/tts/tts_settings_tab.dart';
import 'package:mangayomi/modules/novel/widgets/novel_general_settings_tab.dart';
import 'package:mangayomi/modules/novel/widgets/novel_reader_settings_sheet.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/utils/platform_utils.dart';

class NovelReaderScreen extends ConsumerWidget {
  const NovelReaderScreen({super.key, this.openTts = false}); // GLITCH
  final bool openTts;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ttsSupported = NovelTtsService.instance.isSupported;
    return DefaultTabController(
      length: ttsSupported ? 3 : 2,
      initialIndex: openTts ? (ttsSupported ? 2 : 1) : 0, // GLITCH
      child: Scaffold(
        appBar: AppBar(
          title: Text(context.l10n.novel_reader),
          bottom: TabBar(
            tabs: [
              Tab(text: context.l10n.reader),
              Tab(text: context.l10n.general),
              if (ttsSupported) Tab(text: context.l10n.tts),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            SingleChildScrollView(
              padding: pageInsets(context),
              child: const Column( // GLITCH
                children: [
                  ReaderSettingsTab(),
                  CustomFontsTileGlitch(),
                  NovelDefaultsTilesGlitch(),
                ],
              ),
            ),
            SingleChildScrollView(
              padding: pageInsets(context),
              child: Column( // GLITCH
                children: [
                  const GeneralSettingsTab(),
                  if (!ttsSupported) const NovelTtsTilesGlitch(),
                ],
              ),
            ),
            if (ttsSupported)
              SingleChildScrollView(
                padding: pageInsets(context),
                child: Column( // GLITCH
                  children: [
                    if (ttsEnginePlatformGlitch) const TtsEngineTileGlitch(),
                    const NovelTtsTilesGlitch(),
                    const TtsSettingsTab(),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
