import 'package:mangayomi/glitch/utils/locale_glitch.dart';
import 'package:shiori/shiori.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'upscale_options_glitch.dart';

import 'package:mangayomi/glitch/services/upscale/upscale_engine_glitch.dart'
    show UpscaleStageGlitch;

final upscaleQueueStatusGlitch = ValueNotifier<List<UpscaleStageGlitch>>([]);

Color upscaleStageColorGlitch(UpscaleStageGlitch stage) => switch (stage) {
  UpscaleStageGlitch.waiting =>
    Colors.white38, // shiori: status on the image scrim
  UpscaleStageGlitch.processing => ShioriStatusColors.processing,
  UpscaleStageGlitch.ready => ShioriStatusColors.ready,
  UpscaleStageGlitch.failed => ShioriStatusColors.failed,
};

class UpscaleStatusGlitch extends ConsumerWidget {
  const UpscaleStatusGlitch({
    required this.label,
    this.downloaded = false,
    this.stage,
    this.second,
    super.key,
  });
  final String label;
  final bool downloaded;

  final UpscaleStageGlitch? stage;
  final UpscaleStageGlitch? second;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    bool enabled(UpscaleOptionGlitch option) =>
        ref.watch(upscaleOptionProviderGlitch(option)).asData?.value ??
        option.defaultValue;
    final showLabel = enabled(
      downloaded
          ? UpscaleOptionGlitch.downloadLabel
          : UpscaleOptionGlitch.label,
    );
    final showQueue = !downloaded && enabled(UpscaleOptionGlitch.queue);
    if (!showLabel && !showQueue) return const SizedBox.shrink();
    final ko = context.koGlitch;
    return ValueListenableBuilder<List<UpscaleStageGlitch>>(
      valueListenable: upscaleQueueStatusGlitch,
      builder: (context, stages, _) {
        final dots = showQueue && stages.isNotEmpty;
        final current = showQueue ? stage : null;
        final second = this.second;
        String name(UpscaleStageGlitch stage) => switch (stage) {
          UpscaleStageGlitch.processing => ko ? '처리 중' : 'Processing',
          UpscaleStageGlitch.ready => ko ? '완료' : 'Completed',
          UpscaleStageGlitch.failed => ko ? '실패' : 'Failed',
          UpscaleStageGlitch.waiting => ko ? '대기 중' : 'Waiting',
        };
        if (!showLabel && !dots && current == null) {
          return const SizedBox.shrink();
        }
        return ShioriStatusPill(
          children: [
            if (current != null)
              Semantics(
                label: second == null
                    ? name(current)
                    : '${name(current)}, ${name(second)}',
                child: second == null
                    ? ShioriStatusDot(
                        upscaleStageColorGlitch(current),
                        key: const ValueKey('upscale-current-stage'),
                      )
                    : ShioriStatusDots([
                        upscaleStageColorGlitch(current),
                        upscaleStageColorGlitch(second),
                      ], key: const ValueKey('upscale-current-stages')),
              ),
            if (dots)
              Semantics(
                label: ko
                    ? '업스케일 ${stages.length}개 중 ${stages.where((s) => s == UpscaleStageGlitch.ready).length}개 완료'
                    : '${stages.where((s) => s == UpscaleStageGlitch.ready).length} of ${stages.length} upscaled',
                child: ShioriStatusDots([
                  for (final stage in stages) upscaleStageColorGlitch(stage),
                ]),
              ),
            if (showLabel)
              Text(
                label,
                style: context.shiori.text.badge.copyWith(color: Colors.white),
              ),
          ],
        );
      },
    );
  }
}
