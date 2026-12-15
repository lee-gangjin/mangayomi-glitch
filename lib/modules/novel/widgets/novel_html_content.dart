import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/providers/reader_state_provider.dart';
import 'package:mangayomi/modules/novel/utils/novel_paginator.dart';
import 'package:shiori/shiori.dart';

Color parseNovelColor(String hex, {Color? fallback}) {
  try {
    String hexColor = hex.trim().replaceAll('#', '');
    if (hexColor.length == 6) {
      return Color(int.parse('FF$hexColor', radix: 16));
    } else if (hexColor.length == 8) {
      return Color(int.parse(hexColor, radix: 16));
    }
  } catch (_) {}
  // shiori: the book's own styles, set against whatever page colour the reader chose
  return fallback ?? Colors.grey;
}

TextAlign getNovelTextAlign(NovelTextAlign textAlign) {
  switch (textAlign) {
    case NovelTextAlign.left:
      return TextAlign.left;
    case NovelTextAlign.center:
      return TextAlign.center;
    case NovelTextAlign.right:
      return TextAlign.right;
    case NovelTextAlign.block:
      return TextAlign.justify;
  }
}

/// Bottom strip showing scroll percentage or current page/spread label in the
/// novel reader when enabled.
class NovelScrollProgressBanner extends StatelessWidget {
  final Stream<double> rebuildStream;
  final bool isContinuous;
  final NovelPaginationResult? Function() cachedPagination;
  final PageMode effectivePageMode;
  final int Function() currentSpreadIndex;
  final double Function() offset;
  final double Function() maxOffset;

  const NovelScrollProgressBanner({
    super.key,
    required this.rebuildStream,
    required this.isContinuous,
    required this.cachedPagination,
    required this.effectivePageMode,
    required this.currentSpreadIndex,
    required this.offset,
    required this.maxOffset,
  });

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<double>(
      stream: rebuildStream,
      builder: (context, asyncSnapshot) {
        return Consumer(
          builder: (context, ref, child) {
            final customBackgroundColor = ref.watch(
              novelReaderThemeStateProvider,
            );
            final customTextColor = ref.watch(
              novelReaderTextColorStateProvider,
            );
            final pagination = cachedPagination();
            final String displayLabel;
            if (!isContinuous &&
                pagination != null &&
                pagination.pageCount > 0) {
              displayLabel = effectivePageMode == PageMode.doublePage
                  ? pagination.pageLabelForSpread(currentSpreadIndex())
                  : pagination.pageLabelForIndex(currentSpreadIndex());
            } else {
              final curMax = maxOffset();
              final scrollPercentage = curMax > 0
                  ? ((offset() / curMax) * 100).clamp(0, 100).toInt()
                  : 0;
              displayLabel = '$scrollPercentage %';
            }
            return Row(
              children: [
                Expanded(
                  child: Container(
                    color: Color(
                      int.parse(
                        'FF${customBackgroundColor.replaceAll('#', '')}',
                        radix: 16,
                      ),
                    ),
                    child: Center(
                      child: Padding(
                        padding: const EdgeInsets.all(ShioriSpace.s4),
                        child: Text(
                          displayLabel,
                          style: TextStyle(
                            color: Color(
                              int.parse(
                                'FF${customTextColor.replaceAll('#', '')}',
                                radix: 16,
                              ),
                            ),
                            fontSize: context.shiori.text.row.fontSize,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }
}
