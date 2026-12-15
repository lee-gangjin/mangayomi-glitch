import 'package:material_ui/material_ui.dart';
import 'package:mangayomi/glitch/utils/reader_panel_inset_glitch.dart';
import 'package:mangayomi/modules/reader_common/widgets/reader_app_bar.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:shiori/shiori.dart';

/// The bottom panel of a reader: one floating card that slides up from the bottom edge, with the place in the
/// chapter between the previous and next chapters, and under it what is changed while reading.
///
/// What shows the place and which buttons there are belong to the content.
class ReaderBottomPanel extends StatelessWidget {
  const ReaderBottomPanel({
    super.key,
    required this.shown,
    required this.color,
    required this.onPrevious,
    required this.onNext,
    this.mirrored = false,
    required this.progress,
    required this.actions,
  });

  final bool shown;
  final Color color;
  final VoidCallback? onPrevious, onNext;

  /// Reading right to left: the row runs the other way; [progress] turns its own figures back.
  final bool mirrored;
  final Widget progress;
  final List<Widget> actions;

  /// How far above the bottom edge the panel's top sits, plus a margin: where something shown over it starts.
  static double heightAbove(BuildContext context) =>
      readerPanelBottomInsetGlitch(MediaQuery.of(context)) +
      ShioriSpace.s8 +
      context.shiori.density.rowHeight * 2 +
      1 +
      ShioriSpace.s8;

  /// Tabular, so the slider does not shift as the figures change width.
  static TextStyle label(BuildContext context, {bool muted = false}) =>
      context.shiori.text.meta.copyWith(
        color: muted ? context.shiori.color.fgMuted : context.shiori.color.fg,
        fontWeight: FontWeight.w700,
        fontFeatures: const [FontFeature.tabularFigures()],
      );

  @override
  Widget build(BuildContext context) {
    final duration = ShioriMotion.of(context, ShioriMotion.enter);
    final curve = shown ? ShioriMotion.enterCurve : ShioriMotion.exitCurve;
    final row = context.shiori.density.rowHeight;
    return Positioned(
      left: 0,
      right: 0,
      bottom: 0,
      child: ReaderChromeGate(
        shown: shown,
        child: AnimatedSlide(
          offset: shown ? Offset.zero : const Offset(0, 1),
          duration: duration,
          curve: curve,
          child: AnimatedOpacity(
            opacity: shown ? 1 : 0,
            duration: duration,
            curve: curve,
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                ShioriSpace.s8,
                0,
                ShioriSpace.s8,
                readerPanelBottomInsetGlitch(MediaQuery.of(context)) +
                    ShioriSpace.s8,
              ),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 720),
                  child: Material(
                    color: color,
                    borderRadius: BorderRadius.circular(ShioriShape.sheet),
                    clipBehavior: Clip.antiAlias,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Transform.scale(
                          scaleX: mirrored ? -1 : 1,
                          child: SizedBox(
                            height: row,
                            child: Row(
                              children: [
                                IconButton(
                                  tooltip: context.l10n.previous_chapter,
                                  onPressed: onPrevious,
                                  icon: const Icon(
                                    Symbols.skip_previous_rounded,
                                    fill: 1,
                                  ),
                                ),
                                Expanded(child: progress),
                                IconButton(
                                  tooltip: context.l10n.next_chapter,
                                  onPressed: onNext,
                                  icon: const Icon(
                                    Symbols.skip_next_rounded,
                                    fill: 1,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const Divider(height: 1),
                        SizedBox(
                          height: row,
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                            children: actions,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
