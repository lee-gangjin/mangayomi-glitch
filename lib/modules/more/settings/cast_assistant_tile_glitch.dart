import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shiori/shiori.dart';
import 'package:mangayomi/providers/cast_assistant_glitch.dart';
import 'package:mangayomi/utils/locale_glitch.dart';
import 'package:mangayomi/utils/toast_glitch.dart';
import 'package:material_ui/material_ui.dart';

class CastAssistantTileGlitch extends ConsumerWidget {
  const CastAssistantTileGlitch({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ko = context.koGlitch;
    return ShioriSwitchRow(
      key: const ValueKey('glitch-cast-assistant'),
      title: ko
          ? '영상 송신 어시스턴트에 위임'
          : 'Delegate video casting to Glitch Assistant',
      value: ref.watch(castAssistantProviderGlitch).asData?.value ?? false,
      onChanged: (value) async {
        try {
          await ref.read(castAssistantProviderGlitch.notifier).set(value);
        } catch (_) {
          if (context.mounted) toastSaveFailedGlitch(context);
        }
      },
    );
  }
}
