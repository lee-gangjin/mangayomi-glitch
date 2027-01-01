import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/providers/tts_engine_glitch.dart';
import 'package:mangayomi/utils/locale_glitch.dart';
import 'package:mangayomi/utils/toast_glitch.dart';
import 'package:mangayomi/modules/novel/tts/novel_tts_service.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

class TtsEngineTileGlitch extends ConsumerWidget {
  const TtsEngineTileGlitch({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ko = context.koGlitch;
    final title = ko ? 'TTS 엔진' : 'TTS engine';
    final engines = ref.watch(ttsEnginesProviderGlitch).asData?.value ?? {};
    final saved = ref.watch(ttsEngineProviderGlitch).asData?.value ?? '';
    final current = engines.containsKey(saved) ? saved : '';
    final options = [
      ShioriChoice('', ko ? '시스템 기본' : 'System default'),
      for (final engine in engines.entries)
        ShioriChoice(engine.key, engine.value),
    ];
    return ShioriSettingRow(
      key: const ValueKey('glitch-tts-engine'),
      title: title,
      icon: Symbols.record_voice_over_rounded,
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
          await ref.read(ttsEngineProviderGlitch.notifier).set(picked);
          await NovelTtsService.instance.engineChangedGlitch();
        } catch (_) {
          if (context.mounted) toastSaveFailedGlitch(context);
        }
      },
    );
  }
}
