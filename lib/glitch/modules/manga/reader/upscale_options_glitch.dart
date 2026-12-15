import 'package:mangayomi/glitch/utils/locale_glitch.dart';
import 'package:shiori/shiori.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:mangayomi/glitch/modules/manga/reader/upscale_glitch.dart';

import 'package:mangayomi/glitch/utils/toast_glitch.dart';

import 'package:mangayomi/glitch/services/upscale/upscale_options_glitch.dart';
export 'package:mangayomi/glitch/services/upscale/upscale_options_glitch.dart';

class UpscaleOptionTileGlitch extends ConsumerWidget {
  const UpscaleOptionTileGlitch(this.option, {super.key});
  final UpscaleOptionGlitch option;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ko = context.koGlitch;
    final provider = upscaleOptionProviderGlitch(option);
    final setting = ref.watch(provider);
    return ShioriSwitchRow(
      title: option.title(ko),
      value: setting.asData?.value ?? option.defaultValue,
      onChanged: !setting.hasValue
          ? null
          : (value) async {
              try {
                await ref.read(provider.notifier).set(value);
              } catch (_) {
                if (context.mounted) {
                  toastSaveFailedGlitch(context);
                }
              }
            },
    );
  }
}

class DownloadUpscaleTileGlitch extends ConsumerWidget {
  const DownloadUpscaleTileGlitch({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ko = context.koGlitch;
    final title = ko ? '다운로드 업스케일' : 'Download upscale';
    String label(MangaUpscaleModeGlitch mode) =>
        mode == MangaUpscaleModeGlitch.off
        ? (ko ? '없음' : 'None')
        : mode.title(ko);
    final setting = ref.watch(downloadUpscaleProviderGlitch);
    return ShioriSettingRow(
      title: title,
      trailing: Text(
        label(setting.asData?.value ?? MangaUpscaleModeGlitch.off),
      ),
      onTap: !setting.hasValue
          ? null
          : () async {
              final mode = await showShioriChoice<MangaUpscaleModeGlitch>(
                context,
                title: title,
                selected: setting.asData?.value,
                options: [
                  for (final mode in ref.read(
                    mangaUpscaleChoicesProviderGlitch,
                  ))
                    ShioriChoice(mode, label(mode)),
                ],
              );
              if (mode == null || !context.mounted) return;
              try {
                await ref
                    .read(downloadUpscaleProviderGlitch.notifier)
                    .set(mode);
              } catch (_) {
                if (context.mounted) {
                  toastSaveFailedGlitch(context);
                }
              }
            },
    );
  }
}
