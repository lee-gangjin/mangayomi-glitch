import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shiori/shiori.dart';
import 'package:mangayomi/providers/download_assistant_glitch.dart';
import 'package:mangayomi/utils/locale_glitch.dart';
import 'package:mangayomi/utils/toast_glitch.dart';
import 'package:material_ui/material_ui.dart';

class DownloadAssistantTileGlitch extends ConsumerWidget {
  const DownloadAssistantTileGlitch({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ko = context.koGlitch;
    return ShioriSwitchRow(
      key: const ValueKey('glitch-download-assistant'),
      title: ko ? '다운로드 어시스턴트에 위임' : 'Delegate downloads to Glitch Assistant',
      value: ref.watch(downloadAssistantProviderGlitch).asData?.value ?? false,
      onChanged: (value) async {
        try {
          await ref.read(downloadAssistantProviderGlitch.notifier).set(value);
        } catch (_) {
          if (context.mounted) toastSaveFailedGlitch(context);
        }
      },
    );
  }
}
