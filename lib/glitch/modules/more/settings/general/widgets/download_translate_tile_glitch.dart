import 'package:mangayomi/glitch/utils/locale_glitch.dart';
import 'package:shiori/shiori.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/glitch/providers/download_translate_setting_glitch.dart';
import 'package:mangayomi/glitch/services/translate/page_translate_glitch.dart';
import 'package:mangayomi/glitch/utils/toast_glitch.dart';
import 'package:material_ui/material_ui.dart';

class DownloadTranslateTileGlitch extends ConsumerWidget {
  const DownloadTranslateTileGlitch({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ko = context.koGlitch;
    final setting = ref.watch(pageTranslateProviderGlitch).asData?.value;
    final supported =
        setting != null &&
        (!setting.platformTranslator ||
            ref.watch(appleDefaultTranslationProviderGlitch).asData?.value ==
                true);
    return ShioriSwitchRow(
      key: const ValueKey('glitch-download-translate'),
      title: ko ? '다운로드 미리 번역' : 'Translate downloads ahead',
      value:
          ref.watch(downloadTranslateSettingProviderGlitch).asData?.value ??
          false,
      onChanged: !supported
          ? null
          : (value) async {
              try {
                await ref
                    .read(downloadTranslateSettingProviderGlitch.notifier)
                    .set(value);
              } catch (_) {
                if (context.mounted) toastSaveFailedGlitch(context);
              }
            },
    );
  }
}
