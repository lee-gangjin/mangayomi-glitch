import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';
import 'package:mangayomi/glitch/services/novel_defaults_glitch.dart';
import 'package:mangayomi/glitch/utils/locale_glitch.dart';
import 'package:mangayomi/glitch/utils/toast_glitch.dart';

class NovelTtsTilesGlitch extends ConsumerWidget {
  const NovelTtsTilesGlitch({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ko = context.koGlitch;
    final config = ref.watch(novelDefaultsGlitchProvider);
    final notifier = ref.read(novelDefaultsGlitchProvider.notifier);
    Future<void> save(Future<void> Function() change) async {
      try {
        await change();
      } catch (_) {
        if (context.mounted) toastSaveFailedGlitch(context);
      }
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ShioriSwitchRow(
          key: const ValueKey('glitch-novel-tts-auto-next'),
          title: ko ? 'TTS 다음 회차 연속 듣기' : 'TTS continue to next chapter',
          value: config.ttsAutoNext,
          onChanged: (value) => save(() => notifier.setTtsAutoNext(value)),
        ),
        ShioriSliderRow(
          key: const ValueKey('glitch-novel-tts-next-delay'),
          title: ko ? 'TTS 연속 듣기 대기' : 'TTS continuous playback delay',
          value: config.ttsNextDelaySeconds.toDouble(),
          min: 0,
          max: 10,
          divisions: 10,
          valueLabel: (value) => ko ? '${value.round()}초' : '${value.round()}s',
          onChanged: config.ttsAutoNext
              ? (value) =>
                    save(() => notifier.setTtsNextDelaySeconds(value.round()))
              : null,
        ),
        ShioriSwitchRow(
          key: const ValueKey('glitch-novel-tts-background'),
          title: ko ? 'TTS 백그라운드 재생' : 'TTS background playback',
          value: config.ttsBackground,
          onChanged: (value) => save(() => notifier.setTtsBackground(value)),
        ),
      ],
    );
  }
}
