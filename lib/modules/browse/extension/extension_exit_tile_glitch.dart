import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shiori/shiori.dart';
import 'package:mangayomi/services/upscale/remote_upscale_glitch.dart';
import 'package:mangayomi/services/wireguard/exit_assistant_glitch.dart';
import 'package:mangayomi/services/wireguard/exit_error_glitch.dart';
import 'package:mangayomi/services/wireguard/exit_route_glitch.dart';
import 'package:mangayomi/services/wireguard/exit_store_glitch.dart';
import 'package:mangayomi/utils/locale_glitch.dart';
import 'package:mangayomi/utils/toast_glitch.dart';
import 'package:material_ui/material_ui.dart';

class ExtensionExitTileGlitch extends ConsumerWidget {
  const ExtensionExitTileGlitch({
    super.key,
    required this.sourceId,
    this.title,
    this.supported = true,
    this.assistantOffered = exitAssistantOfferedGlitch,
  });

  final int sourceId;
  final String? title;
  final bool supported;
  final Future<bool> Function() assistantOffered;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ko = context.koGlitch;
    final current =
        ref.watch(sourceExitGlitchProvider).asData?.value[sourceId] ?? '';
    final nodes = ref.watch(exitNodesGlitchProvider).asData?.value ?? const [];
    final assistant =
        ref
            .watch(remoteUpscaleConfigProviderGlitch)
            .asData
            ?.value
            .url
            .trim()
            .isNotEmpty ??
        false;
    final known = {
      '',
      if (assistant) exitAssistantGlitch,
      for (final node in nodes) node.exit,
    };
    return ShioriValueRow<String>(
      key: const ValueKey('glitch-extension-exit'),
      title: title ?? (ko ? '출구 노드' : 'Exit node'),
      value: supported ? current : '',
      options: [
        ShioriChoice(
          '',
          supported ? (ko ? '없음' : 'None') : (ko ? '지원 안 함' : 'Not supported'),
        ),
        if (assistant)
          ShioriChoice(
            exitAssistantGlitch,
            exitLabelGlitch(exitAssistantGlitch, ko),
          ),
        for (final node in nodes) ShioriChoice(node.exit, node.name),
        if (supported && !known.contains(current))
          ShioriChoice(
            current,
            '${exitLabelGlitch(current, ko)} ${ko ? '(이 기기에 없음)' : '(not on this device)'}',
          ),
      ],
      onChanged: !supported
          ? null
          : (value) async {
              try {
                if (value == exitAssistantGlitch && !await assistantOffered()) {
                  botToast(
                    ko
                        ? '글리치 어시스턴트가 출구를 제공하지 않습니다.'
                        : 'Glitch Assistant does not offer an exit.',
                    second: 4,
                  );
                  return;
                }
                await ref
                    .read(sourceExitGlitchProvider.notifier)
                    .set(sourceId, value.isEmpty ? null : value);
              } catch (_) {
                if (context.mounted) toastSaveFailedGlitch(context);
              }
            },
    );
  }
}
