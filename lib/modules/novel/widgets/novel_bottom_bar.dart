import "package:mangayomi/glitch/modules/reader_common/reader_chapter_turn_glitch.dart"; // GLITCH

import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/modules/reader_common/widgets/btn_chapter_list_dialog.dart';
import 'package:mangayomi/modules/reader_common/widgets/reader_bottom_panel.dart';
import 'package:mangayomi/providers/reader_state_provider.dart';
import 'package:mangayomi/modules/novel/novel_reader_controller_provider.dart';
import 'package:mangayomi/modules/novel/utils/novel_paginator.dart';
import 'package:mangayomi/modules/novel/utils/reading_time.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:shiori/shiori.dart';

/// Shows the font size slider + preset chips bottom sheet for the novel reader.
void showNovelFontSizeBottomSheet(
  BuildContext context, {
  required ValueChanged<int> onFontSizeChanged,
}) {
  showShioriSheet<void>(
    context,
    builder: (context) => Consumer(
      builder: (context, ref, _) {
        final currentFontSize = ref.watch(novelFontSizeStateProvider);
        void setSize(int size, {bool end = true}) {
          ref.read(novelFontSizeStateProvider.notifier).set(size, end: end);
          onFontSizeChanged(size);
        }

        return SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ShioriSliderRow(
                icon: Symbols.format_size_rounded,
                title: context.l10n.font_size,
                value: currentFontSize.toDouble().clamp(8, 40),
                min: 8,
                max: 40,
                divisions: 32,
                valueLabel: (v) => '${v.round()} px',
                stepTooltips: (context.l10n.decrease, context.l10n.increase),
                defaultValue: 14,
                onReset: () => setSize(14),
                resetTooltip: context.l10n.reset,
                onChanged: (v) => setSize(v.round(), end: false),
                onChangeEnd: (v) => ref
                    .read(novelFontSizeStateProvider.notifier)
                    .set(v.round()),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  ShioriSpace.s16,
                  0,
                  ShioriSpace.s16,
                  ShioriSpace.s16,
                ),
                child: Wrap(
                  spacing: ShioriSpace.s8,
                  runSpacing: ShioriSpace.s8,
                  alignment: WrapAlignment.center,
                  children: [
                    for (final size in [12, 14, 16, 18, 20, 24, 28])
                      ChoiceChip(
                        label: Text('$size'),
                        selected: currentFontSize == size,
                        onSelected: (_) => setSize(size),
                      ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    ),
  );
}

/// The novel reader's bottom panel: the place in the chapter as pages or as a percentage, and the text's own buttons.
class NovelBottomBar extends ConsumerWidget {
  final ValueChanged<double> onProgress;
  final Chapter chapter;
  final NovelReaderController readerController;
  final bool isVisible;
  final Color Function(BuildContext) backgroundColor;
  final Stream<double> rebuildStream;
  final ReaderMode readerMode;
  final PageMode effectivePageMode;
  final NovelPaginationResult? Function() cachedPagination;
  final int Function() currentSpreadIndex;
  final PageController spreadController;
  final double Function() offset;
  final double Function() maxOffset;
  final double? Function() chapterMinutes;
  final bool ttsSupported;
  final bool showTts;
  final ValueChanged<int> onFontSizeChanged;
  final void Function(ReaderMode mode, PageMode pageMode) onLayoutModeCycled;
  final VoidCallback onToggleTts;
  final VoidCallback onOpenSettings;

  const NovelBottomBar({
    super.key,
    required this.onProgress,
    required this.chapter,
    required this.readerController,
    required this.isVisible,
    required this.backgroundColor,
    required this.rebuildStream,
    required this.readerMode,
    required this.effectivePageMode,
    required this.cachedPagination,
    required this.currentSpreadIndex,
    required this.spreadController,
    required this.offset,
    required this.maxOffset,
    required this.chapterMinutes,
    required this.ttsSupported,
    required this.showTts,
    required this.onFontSizeChanged,
    required this.onLayoutModeCycled,
    required this.onToggleTts,
    required this.onOpenSettings,
  });

  /// A figure, the slider, a figure.
  Widget _place(
    BuildContext context, {
    required String at,
    required String end,
    required double value,
    required ValueChanged<double> onChanged,
  }) => Row(
    children: [
      const SizedBox(width: ShioriSpace.s8),
      Text(at, style: ReaderBottomPanel.label(context)),
      Expanded(
        child: SliderTheme(
          data: SliderTheme.of(context).copyWith(
            trackHeight: 2.5,
            thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6.0),
            overlayShape: const RoundSliderOverlayShape(overlayRadius: 12.0),
          ),
          child: Slider(onChanged: onChanged, value: value),
        ),
      ),
      // Bounded, not flexible: a flexible figure would take half the row from the slider.
      ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 96),
        child: Text(
          end,
          style: ReaderBottomPanel.label(context, muted: true),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
      const SizedBox(width: ShioriSpace.s8),
    ],
  );

  Widget _progress(BuildContext context) {
    if (!readerMode.isContinuous) {
      final pagination = cachedPagination();
      final isDouble = effectivePageMode == PageMode.doublePage;
      final total = isDouble
          ? (pagination?.spreadCount ?? 1)
          : (pagination?.pageCount ?? 1);
      final index = currentSpreadIndex().clamp(0, max(0, total - 1)).toInt();
      return _place(
        context,
        at: isDouble
            ? (pagination?.spreadLabelForSpread(index) ?? '${index + 1}')
            : '${index + 1}',
        end: '${pagination?.pageCount ?? total}',
        value: total > 1 ? (index / (total - 1)).clamp(0.0, 1.0) : 0.0,
        onChanged: (value) {
          if (total > 1 && spreadController.hasClients) {
            spreadController.jumpToPage((value * (total - 1)).round());
          }
        },
      );
    }
    final extent = maxOffset();
    final percent = extent > 0
        ? ((offset() / extent) * 100).clamp(0, 100).toInt()
        : 0;
    final minutes = chapterMinutes();
    return _place(
      context,
      at: '$percent%',
      end: minutes == null
          ? '100%'
          : context.l10n.minutes_left(minutesLeft(minutes, percent / 100)),
      value: percent / 100,
      onChanged: onProgress,
    );
  }

  void _cycleLayout(WidgetRef ref) {
    final auto = ref.read(doublePageAutoStateProvider.notifier);
    if (readerMode.isContinuous) {
      readerController.setReaderMode(ReaderMode.ltr);
      readerController.setPageMode(PageMode.onePage);
      auto.set(false);
      onLayoutModeCycled(ReaderMode.ltr, PageMode.onePage);
    } else if (effectivePageMode == PageMode.onePage) {
      readerController.setPageMode(PageMode.doublePage);
      auto.set(false);
      onLayoutModeCycled(readerMode, PageMode.doublePage);
    } else {
      readerController.setReaderMode(ReaderMode.verticalContinuous);
      onLayoutModeCycled(ReaderMode.verticalContinuous, effectivePageMode);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final accent = context.shiori.color.accentInk;
    final turn = ReaderChapterTurnGlitch.of(context)!;
    final isDouble = effectivePageMode == PageMode.doublePage;
    return ReaderBottomPanel(
      shown: isVisible,
      color: backgroundColor(context),
      onPrevious: readerController.hasPreviousChapter
          ? () => turn.turn(false)
          : null,
      onNext: readerController.hasNextChapter ? () => turn.turn(true) : null,
      progress: StreamBuilder<double>(
        stream: rebuildStream,
        builder: (context, _) => _progress(context),
      ),
      actions: [
        IconButton(
          tooltip: l10n.chapters,
          onPressed: () => showChapterListPanel(
            context,
            title: l10n.chapters,
            chapter: chapter,
          ),
          icon: const Icon(Symbols.format_list_numbered_rounded),
        ),
        IconButton(
          tooltip: l10n.font_size,
          onPressed: () => showNovelFontSizeBottomSheet(
            context,
            onFontSizeChanged: onFontSizeChanged,
          ),
          icon: const Icon(Symbols.format_size_rounded),
        ),
        IconButton(
          tooltip: readerMode.isContinuous
              ? l10n.reading_mode_vertical_continuous
              : (isDouble ? l10n.double_page : l10n.single_page),
          onPressed: () => _cycleLayout(ref),
          icon: Icon(
            readerMode.isContinuous
                ? Symbols.swap_vert_rounded
                : (isDouble
                      ? Symbols.auto_stories_rounded
                      : Symbols.article_rounded),
            color: !readerMode.isContinuous ? accent : null,
          ),
        ),
        if (ttsSupported)
          IconButton(
            tooltip: l10n.tts,
            onPressed: onToggleTts,
            icon: Icon(
              Symbols.record_voice_over_rounded,
              fill: showTts ? 1 : 0,
              color: showTts ? accent : null,
            ),
          ),
        IconButton(
          tooltip: l10n.settings,
          onPressed: onOpenSettings,
          icon: const Icon(Symbols.tune_rounded),
        ),
      ],
    );
  }
}
