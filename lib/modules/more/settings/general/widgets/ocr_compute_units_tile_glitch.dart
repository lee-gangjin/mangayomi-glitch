import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/providers/ocr_compute_units_glitch.dart';
import 'package:mangayomi/services/translate/device_ocr_glitch.dart';
import 'package:mangayomi/utils/locale_glitch.dart';
import 'package:mangayomi/utils/toast_glitch.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

class OcrComputeUnitsTileGlitch extends ConsumerWidget {
  const OcrComputeUnitsTileGlitch({super.key, this.decode = false});

  final bool decode;

  static const titleKo = '글자 인식 연산 장치';
  static const titleEn = 'Text recognition compute unit';
  static const decodeTitleKo = '글자 해독 연산 장치';
  static const decodeTitleEn = 'Text decoding compute unit';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ko = context.koGlitch;
    final title = decode
        ? (ko ? decodeTitleKo : decodeTitleEn)
        : (ko ? titleKo : titleEn);
    final provider = decode
        ? ocrDecodeUnitsProviderGlitch
        : ocrComputeUnitsProviderGlitch;
    final current = ref.watch(provider).asData?.value ?? 'auto';
    final options = [
      ShioriChoice(
        'auto',
        decode
            ? (ko ? '자동 (인식과 같음)' : 'Auto (same as recognition)')
            : (ko ? '자동' : 'Auto'),
      ),
      const ShioriChoice('gpu', 'GPU'),
      const ShioriChoice('cpu', 'CPU'),
    ];
    return ValueListenableBuilder(
      valueListenable: deviceOcrBackendGlitch,
      builder: (context, backend, _) => ShioriSettingRow(
        key: ValueKey(
          decode ? 'glitch-ocr-decode-units' : 'glitch-ocr-compute-units',
        ),
        title: title,
        subtitle: decode ? null : backend,
        icon: decode ? Symbols.text_fields_rounded : Symbols.memory_rounded,
        trailing: Text(options.firstWhere((o) => o.value == current).label),
        onTap: () async {
          final picked = await showShioriChoice<String>(
            context,
            title: title,
            selected: current,
            options: options,
          );
          if (picked == null || !context.mounted) return;
          try {
            await (decode
                ? ref.read(ocrDecodeUnitsProviderGlitch.notifier).set(picked)
                : ref.read(ocrComputeUnitsProviderGlitch.notifier).set(picked));
          } catch (_) {
            if (context.mounted) toastSaveFailedGlitch(context);
            return;
          }
          unawaited(deviceOcrWarmUpGlitch());
        },
      ),
    );
  }
}
