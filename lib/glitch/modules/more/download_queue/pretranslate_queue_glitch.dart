import 'dart:async';

import 'package:mangayomi/glitch/services/translate/ai_api_glitch.dart';

import 'package:mangayomi/glitch/modules/manga/download/pretranslate_request_glitch.dart';
import 'package:mangayomi/glitch/services/translate/download_translate_glitch.dart';
import 'package:mangayomi/glitch/utils/locale_glitch.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/modules/widgets/tv_menu.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/repositories/chapter_repository.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

String pretranslateStatusTextGlitch(
  DownloadTranslateProgressGlitch progress, {
  required bool ko,
}) {
  final pages = progress.total == 0
      ? null
      : '${progress.done}/${progress.total}${ko ? '쪽' : ' pages'}';
  return switch (progress.state) {
    DownloadTranslateStateGlitch.queued =>
      ko ? '미리 번역 대기' : 'Translate ahead queued',
    DownloadTranslateStateGlitch.running => [
      ko ? '미리 번역' : 'Translating ahead',
      ?pages,
    ].join(' · '),
    DownloadTranslateStateGlitch.paused => [
      ko ? '미리 번역 멈춤' : 'Translate ahead paused',
      ?progress.error,
    ].join(' · '),
    DownloadTranslateStateGlitch.failed => [
      ko ? '미리 번역 실패' : 'Translate ahead failed',
      ?pages,
      if (progress.error case final error?)
        aiApiErrorTextGlitch(error, ko: ko) ?? error,
    ].join(' · '),
  };
}

class PretranslateQueueGlitch extends StatelessWidget {
  const PretranslateQueueGlitch({super.key, this.empty});
  final Widget? empty;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: downloadTranslateStatesGlitch,
    builder: (context, states, _) {
      if (states.isEmpty) return empty ?? const SizedBox.shrink();
      final rows = [
        for (final MapEntry(key: id, value: progress) in states.entries)
          _PretranslateRowGlitch(key: ValueKey(id), id: id, progress: progress),
      ];
      return empty == null ? Column(children: rows) : ListView(children: rows);
    },
  );
}

class _PretranslateRowGlitch extends StatelessWidget {
  const _PretranslateRowGlitch({
    super.key,
    required this.id,
    required this.progress,
  });
  final int id;
  final DownloadTranslateProgressGlitch progress;

  @override
  Widget build(BuildContext context) {
    final tokens = context.shiori;
    final ko = context.koGlitch;
    final l10n = l10nLocalizations(context)!;
    final chapter = chapterRepository.findByIdSync(id);
    if (chapter != null && !chapter.manga.isLoaded) chapter.manga.loadSync();
    final failed =
        progress.state == DownloadTranslateStateGlitch.failed ||
        progress.state == DownloadTranslateStateGlitch.paused;
    final value = progress.total > 0 ? progress.done / progress.total : 0.0;
    final actions = [
      if (failed)
        (l10n.retry, Symbols.refresh_rounded, () => _retry(context, chapter)),
      (
        l10n.cancel,
        Symbols.close_rounded,
        () => cancelDownloadTranslateGlitch(id),
      ),
    ];
    return SizedBox(
      height: tokens.density.rowHeight + ShioriSpace.s16,
      child: Row(
        children: [
          const Padding(
            padding: EdgeInsets.all(ShioriSpace.s8),
            child: Icon(Symbols.translate_rounded, fill: 1),
          ),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  chapter?.manga.value?.name ?? '',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: tokens.text.row.copyWith(color: tokens.color.fg),
                ),
                Text(
                  chapter?.name ?? '',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: tokens.caption,
                ),
                Text(
                  pretranslateStatusTextGlitch(progress, ko: ko),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: tokens.text.meta.copyWith(
                    color: failed
                        ? tokens.color.error.foreground
                        : tokens.color.fgMuted,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(height: ShioriSpace.s4),
                ShioriProgressBar(
                  value: value,
                  height: ShioriSpace.s4,
                  color: failed
                      ? tokens.color.error.foreground
                      : tokens.color.accent,
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(ShioriSpace.s8),
            child: isTv
                ? IconButton(
                    tooltip: MaterialLocalizations.of(context)
                        .moreButtonTooltip,
                    icon: const Icon(Symbols.more_vert_rounded, fill: 1),
                    onPressed: () async {
                      final picked = await showTvMenu(
                        context,
                        title: chapter?.manga.value?.name ?? '',
                        options: [
                          for (final (label, _, _) in actions)
                            TvMenuOption(label),
                        ],
                      );
                      if (picked != null) actions[picked].$3();
                    },
                  )
                : ShioriMenuButton(
                    tooltip: MaterialLocalizations.of(context)
                        .moreButtonTooltip,
                    items: [
                      for (final (label, icon, act) in actions)
                        ShioriMenuItem(
                          label: label,
                          icon: icon,
                          onSelected: act,
                        ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  void _retry(BuildContext context, Chapter? chapter) {
    final retry = downloadTranslateJobsGlitch[id]?.retry;
    if (retry != null) return retry();
    if (chapter == null) return;
    downloadTranslateStateGlitch(id, null);
    unawaited(pretranslateChapterGlitch(context, chapter));
  }
}
