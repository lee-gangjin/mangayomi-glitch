import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/providers/ocr_preload_setting_glitch.dart';
import 'package:mangayomi/utils/locale_glitch.dart';
import 'package:mangayomi/utils/toast_glitch.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

class OcrPreloadTileGlitch extends ConsumerWidget {
  const OcrPreloadTileGlitch({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ko = context.koGlitch;
    return ShioriSwitchRow(
      key: const ValueKey('glitch-ocr-preload'),
      title: ko
          ? '시작할 때 기기 글자 인식 모델 불러오기'
          : 'Load device text recognition model at startup',
      value: ref.watch(ocrPreloadSettingProviderGlitch).asData?.value ?? false,
      onChanged: (value) async {
        try {
          await ref.read(ocrPreloadSettingProviderGlitch.notifier).set(value);
        } catch (_) {
          if (context.mounted) toastSaveFailedGlitch(context);
        }
      },
    );
  }
}
