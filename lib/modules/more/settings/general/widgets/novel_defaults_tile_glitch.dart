import 'package:mangayomi/utils/locale_glitch.dart';
import 'package:mangayomi/modules/reader_common/widgets/tap_layout_row_glitch.dart';
import 'package:shiori/shiori.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/services/novel_defaults_glitch.dart';
import 'package:mangayomi/utils/toast_glitch.dart';
import 'package:mangayomi/providers/l10n_providers.dart';

class NovelDefaultsTilesGlitch extends ConsumerWidget {
  const NovelDefaultsTilesGlitch({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ko = context.koGlitch;
    final l10n = context.l10n;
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
        TapLayoutRowGlitch(
          key: const ValueKey('glitch-novel-tap-layout'),
          value: config.navigationLayout,
          includeDisabled: false,
          onChanged: (value) => save(() => notifier.setNavigationLayout(value)),
        ),
        ShioriValueRow<int>(
          key: const ValueKey('glitch-novel-tap-inversion'),
          title: l10n.tapping_inversion,
          value: config.tappingInversion,
          options: [
            ShioriChoice(0, l10n.tapping_inversion_none),
            ShioriChoice(1, l10n.tapping_inversion_horizontal),
            ShioriChoice(2, l10n.tapping_inversion_vertical),
            ShioriChoice(3, l10n.tapping_inversion_both),
          ],
          onChanged: (value) => save(() => notifier.setTappingInversion(value)),
        ),
        ShioriSwitchRow(
          key: const ValueKey('glitch-novel-navigation-overlay'),
          title: l10n.show_navigation_overlay_on_start,
          value: config.showNavigationOverlayOnStart,
          onChanged: (value) =>
              save(() => notifier.setShowNavigationOverlayOnStart(value)),
        ),
        ShioriSwitchRow(
          key: const ValueKey('glitch-novel-ltr-default'),
          title: ko ? '왼쪽에서 오른쪽으로 보기 기본값' : 'Left to right by default',
          value: config.ltrByDefault,
          onChanged: (value) => save(() => notifier.setLtrByDefault(value)),
        ),
        ShioriSwitchRow(
          key: const ValueKey('glitch-novel-skip-chapter-page'),
          title: ko ? '회차 준비 페이지 건너뛰기' : 'Skip chapter transition page',
          value: config.skipChapterPage,
          onChanged: (value) => save(() => notifier.setSkipChapterPage(value)),
        ),
        ShioriSliderRow(
          key: const ValueKey('glitch-novel-paragraph-spacing'),
          title: ko ? '문단 간격' : 'Paragraph spacing',
          value: config.paragraphSpacing.toDouble(),
          min: 0,
          max: 40,
          divisions: 40,
          valueLabel: (v) => '${v.round()} px',
          defaultValue: 8,
          onReset: () => save(() => notifier.setParagraphSpacing(8)),
          resetTooltip: l10n.reset,
          onChanged: (v) => save(() => notifier.setParagraphSpacing(v.round())),
        ),
      ],
    );
  }
}
