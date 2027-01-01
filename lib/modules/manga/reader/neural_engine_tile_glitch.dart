import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/providers/neural_engine_glitch.dart';
import 'package:mangayomi/services/upscale/npu_prepare_glitch.dart';
import 'package:mangayomi/utils/locale_glitch.dart';
import 'package:mangayomi/utils/toast_glitch.dart';
import 'package:mangayomi/utils/error_toast.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

class NeuralEngineTileGlitch extends ConsumerWidget {
  const NeuralEngineTileGlitch({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!NeuralEngineGlitch.platform) return const SizedBox.shrink();
    ref.watch(npuPrepareProviderGlitch);
    final ready = NeuralEngineGlitch.ready;
    return ShioriSwitchRow(
      key: const ValueKey('glitch-neural-engine'),
      title: !NeuralEngineGlitch.android
          ? 'Neural Engine'
          : ready
          ? 'NPU'
          : context.koGlitch
          ? 'NPU (준비 필요)'
          : 'NPU (preparation required)',
      value: ref.watch(neuralEngineProviderGlitch).asData?.value ?? false,
      onChanged: !ready
          ? null
          : (value) async {
              try {
                await ref.read(neuralEngineProviderGlitch.notifier).set(value);
              } catch (_) {
                if (context.mounted) toastSaveFailedGlitch(context);
              }
            },
    );
  }
}

class NpuPrepareTileGlitch extends ConsumerWidget {
  const NpuPrepareTileGlitch({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!NeuralEngineGlitch.android || !NeuralEngineGlitch.bundle) {
      return const SizedBox.shrink();
    }
    final ko = context.koGlitch;
    final unit = NeuralEngineGlitch.platform ? 'NPU' : 'GPU';
    final (phase, percent) = ref.watch(npuPrepareProviderGlitch);
    final notifier = ref.read(npuPrepareProviderGlitch.notifier);
    final megabytes = (NpuPrepareGlitch.size / 1e6).round();
    Future<void> prepare() async {
      await notifier.prepare();
      if (ref.read(npuPrepareProviderGlitch).$1 == NpuPhaseGlitch.failed) {
        toastError(
          notifier.error!,
          source: 'glitch-npu-prepare',
          message:
              '${ko ? '$unit 파일을 내려받지 못했습니다.' : 'Could not download the $unit files.'} ${errorToastMessage(notifier.error!)}',
        );
      }
    }

    return ShioriSettingRow(
      key: const ValueKey('glitch-npu-prepare'),
      title: ko ? '$unit 준비' : '$unit preparation',
      subtitle: switch (phase) {
        NpuPhaseGlitch.missing =>
          ko ? '준비 안 됨 · $megabytes MB' : 'Not prepared · $megabytes MB',
        NpuPhaseGlitch.downloading =>
          ko ? '내려받는 중 $percent%' : 'Downloading $percent%',
        NpuPhaseGlitch.ready => ko ? '준비됨' : 'Prepared',
        NpuPhaseGlitch.failed => ko ? '실패' : 'Failed',
        NpuPhaseGlitch.stopped =>
          ko
              ? '$unit 실행 중 앱이 종료됨 (${NeuralEngineGlitch.npuStopped})'
              : 'The app closed while running the $unit (${NeuralEngineGlitch.npuStopped})',
      },
      onTap: switch (phase) {
        NpuPhaseGlitch.downloading => null,
        NpuPhaseGlitch.ready || NpuPhaseGlitch.stopped => () async {
          final confirmed = await showShioriConfirm(
            context,
            title: ko ? '$unit 준비 삭제' : 'Delete $unit preparation',
            message: ko ? '$unit 파일을 삭제합니다.' : 'Deletes the $unit files.',
            confirmLabel: context.l10n.delete,
            cancelLabel: context.l10n.cancel,
            destructive: true,
          );
          if (confirmed == true) await notifier.delete();
        },
        _ => prepare,
      },
    );
  }
}
