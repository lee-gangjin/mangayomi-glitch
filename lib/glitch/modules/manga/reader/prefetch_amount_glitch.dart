import 'package:shiori/shiori.dart';
import 'package:mangayomi/glitch/providers/prefetch_amount_glitch.dart';
export 'package:mangayomi/glitch/providers/prefetch_amount_glitch.dart';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:mangayomi/glitch/utils/toast_glitch.dart';

class PrefetchAmountTileGlitch extends ConsumerWidget {
  const PrefetchAmountTileGlitch({
    required this.provider,
    required this.title,
    required this.fallback,
    super.key,
  });
  final AsyncNotifierProvider<PrefetchAmountNotifierGlitch, int> provider;
  final String title;
  final int fallback;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final setting = ref.watch(provider);
    Future<void> save(double value) async {
      try {
        await ref.read(provider.notifier).set(value.round());
      } catch (_) {
        if (context.mounted) {
          toastSaveFailedGlitch(context);
        }
      }
    }

    return ShioriSliderRow(
      title: title,
      value: (setting.asData?.value ?? fallback).toDouble(),
      min: 0,
      max: 10,
      divisions: 10,
      onChanged: setting.hasValue ? save : null,
    );
  }
}
