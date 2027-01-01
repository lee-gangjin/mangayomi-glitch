import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';
import 'package:mangayomi/utils/locale_glitch.dart';
import 'package:mangayomi/utils/toast_glitch.dart';
import 'package:mangayomi/providers/detail_visibility.dart';

class DetailVisibilityTileGlitch extends ConsumerWidget {
  const DetailVisibilityTileGlitch({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final value = ref.watch(hideDetailDiscoveryGlitchProvider);
    final ko = context.koGlitch;
    return ShioriSwitchRow(
      title: ko ? '추천·관련 항목 숨기기' : 'Hide recommendations and related titles',
      value: value.value ?? false,
      onChanged: value.isLoading
          ? null
          : (hidden) async {
              try {
                await ref
                    .read(hideDetailDiscoveryGlitchProvider.notifier)
                    .setHidden(hidden);
              } catch (_) {
                if (context.mounted) {
                  toastSaveFailedGlitch(context);
                }
              }
            },
    );
  }
}
