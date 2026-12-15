import 'package:mangayomi/glitch/utils/locale_glitch.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/glitch/services/extension_reading_glitch.dart';
import 'package:mangayomi/glitch/utils/toast_glitch.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/modules/manga/reader/widgets/reader_mode_glyph.dart';
import 'package:mangayomi/modules/more/settings/reader/reader_screen.dart';
import 'package:shiori/shiori.dart';
import 'package:mangayomi/glitch/modules/browse/extension/extension_upscale_tile_glitch.dart';
import 'package:mangayomi/glitch/services/upscale/upscale_glitch.dart';
import 'package:mangayomi/glitch/providers/video_enhance_glitch.dart';
import 'package:mangayomi/glitch/modules/browse/extension/extension_exit_tile_glitch.dart';
import 'package:mangayomi/glitch/services/wireguard/exit_store_glitch.dart';

class ExtensionReadingTileGlitch extends ConsumerWidget {
  const ExtensionReadingTileGlitch({super.key, required this.source});

  final Source source;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final exit = exitSupportedGlitch(source);
    if ((source.itemType != ItemType.manga &&
            source.itemType != ItemType.anime &&
            !exit) ||
        source.id == null) {
      return const SizedBox.shrink();
    }
    final ko = context.koGlitch;
    final mode = ref.watch(extensionReadingGlitchProvider)[source.id];
    return Column(
      children: [
        const Divider(),
        ShioriSettingsGroup(
          children: [
            if (source.itemType == ItemType.manga)
              ShioriValueRow<int>(
                title: ko ? '확장 기본 읽기 설정' : 'Extension default reading mode',
                value: mode?.index ?? -1,
                options: [
                  ShioriChoice(-1, ko ? '뷰어 기본 설정' : 'Viewer default'),
                  for (final mode in ReaderMode.values)
                    ShioriChoice(
                      mode.index,
                      getReaderModeName(mode, context),
                      leading: ReaderModeGlyph(mode),
                    ),
                ],
                onChanged: (value) async {
                  try {
                    await ref
                        .read(extensionReadingGlitchProvider.notifier)
                        .setMode(
                          source.id!,
                          value == -1 ? null : ReaderMode.values[value],
                        );
                  } catch (_) {
                    if (context.mounted) toastSaveFailedGlitch(context);
                  }
                },
              ),
            if (source.itemType == ItemType.manga)
              ExtensionUpscaleTileGlitch(
                sourceId: source.id!,
                provider: extensionMangaUpscaleProviderGlitch,
                choices: ref.watch(mangaUpscaleChoicesProviderGlitch),
              )
            else if (source.itemType == ItemType.anime)
              ExtensionUpscaleTileGlitch(
                sourceId: source.id!,
                provider: extensionVideoUpscaleProviderGlitch,
                choices: ref.watch(videoUpscaleChoicesProviderGlitch),
              ),
            if (exit) ExtensionExitTileGlitch(sourceId: source.id!),
          ],
        ),
      ],
    );
  }
}
