import 'package:shiori/shiori.dart';
import 'package:mangayomi/providers/grid_extent_glitch.dart';
import 'package:mangayomi/utils/locale_glitch.dart';
import 'package:mangayomi/utils/toast_glitch.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:material_ui/material_ui.dart';

class GridExtentTileGlitch extends StatelessWidget {
  const GridExtentTileGlitch({super.key});

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final extent = GridExtentGlitch.of(context);
    Future<void> save(double value) async {
      try {
        await GridExtentGlitch.save(value);
      } catch (_) {
        if (context.mounted) toastSaveFailedGlitch(context);
      }
    }

    return ShioriSliderRow(
      key: const ValueKey('glitch-grid-extent'),
      title: context.koGlitch ? '자동 격자 표지 최대 폭' : 'Auto grid cover max width',
      value: extent,
      min: GridExtentGlitch.min,
      max: GridExtentGlitch.max,
      divisions: ((GridExtentGlitch.max - GridExtentGlitch.min) / 10).round(),
      valueLabel: (v) =>
          '${v.round()} · ${context.l10n.n_per_row('${GridExtentGlitch.columns(width, v)}')}',
      defaultValue: GridExtentGlitch.fallback,
      onReset: () => save(GridExtentGlitch.fallback),
      onChanged: (v) => GridExtentGlitch.value.value = v,
      onChangeEnd: save,
    );
  }
}
