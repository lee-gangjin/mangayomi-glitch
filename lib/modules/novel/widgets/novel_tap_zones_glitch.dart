import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mangayomi/services/novel_defaults_glitch.dart';
import 'package:mangayomi/modules/manga/reader/widgets/reader_gesture_handler.dart';
import 'package:mangayomi/modules/manga/reader/widgets/navigation_overlay.dart';

class NovelTapZonesGlitch extends ConsumerStatefulWidget {
  const NovelTapZonesGlitch({
    super.key,
    required this.usePageTapZones,
    required this.isContinuousMode,
    required this.isRTL,
    required this.onPageStep,
    required this.onToggleUi,
  });

  final bool usePageTapZones;
  final bool isContinuousMode;
  final bool isRTL;
  final ValueChanged<double> onPageStep;
  final VoidCallback onToggleUi;

  @override
  ConsumerState<NovelTapZonesGlitch> createState() => _NovelTapZonesState();
}

class _NovelTapZonesState extends ConsumerState<NovelTapZonesGlitch> {
  bool _dismissed = false;

  @override
  Widget build(BuildContext context) {
    final config = ref.watch(novelDefaultsGlitchProvider);
    final enabled = widget.usePageTapZones || !widget.isContinuousMode;
    return Stack(
      children: [
        ReaderGestureHandler(
          usePageTapZones: enabled,
          isRTL: widget.isRTL,
          hasImageError: false,
          isContinuousMode: widget.isContinuousMode,
          navigationLayout: config.navigationLayout,
          tappingInversion: config.tappingInversion,
          onPreviousPage: () => widget.onPageStep(-100),
          onNextPage: () => widget.onPageStep(100),
          onToggleUI: widget.onToggleUi,
        ),
        if (config.showNavigationOverlayOnStart && !_dismissed)
          Positioned.fill(
            child: ReaderNavigationOverlay(
              navigationLayout: enabled ? config.navigationLayout : 5,
              tappingInversion: config.tappingInversion,
              isRTL: widget.isRTL,
              onClose: () => setState(() => _dismissed = true),
            ),
          ),
      ],
    );
  }
}
