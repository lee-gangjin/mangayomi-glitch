import 'package:mangayomi/utils/locale_glitch.dart';
import 'package:shiori/shiori.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/providers/seek_hide_glitch.dart';
import 'package:mangayomi/utils/toast_glitch.dart';
import 'package:material_ui/material_ui.dart';

class SeekHideTileGlitch extends ConsumerWidget {
  const SeekHideTileGlitch({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ko = context.koGlitch;
    return ShioriSwitchRow(
      key: const ValueKey('glitch-seek-hide'),
      title: ko ? '탐색 시 재생 아이콘 숨기기' : 'Hide play icon while seeking',
      value: ref.watch(seekHideProviderGlitch).asData?.value ?? false,
      onChanged: (value) async {
        try {
          await ref.read(seekHideProviderGlitch.notifier).set(value);
        } catch (_) {
          if (context.mounted) toastSaveFailedGlitch(context);
        }
      },
    );
  }
}
