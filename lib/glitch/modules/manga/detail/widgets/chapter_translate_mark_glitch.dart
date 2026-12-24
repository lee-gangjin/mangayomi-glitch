import 'package:mangayomi/glitch/services/translate/assistant_context_glitch.dart';
import 'package:mangayomi/glitch/services/translate/ai_api_glitch.dart';

import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/glitch/services/translate/download_translate_glitch.dart';
import 'package:mangayomi/glitch/services/translate/page_translate_glitch.dart';
import 'package:mangayomi/glitch/services/upscale/remote_upscale_glitch.dart';
import 'package:mangayomi/glitch/utils/locale_glitch.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shiori/shiori.dart';

class DownloadTranslationMarksGlitch {
  DownloadTranslationMarksGlitch(
    this.setting,
    this.target,
    this.assistant,
    this.names,
  );
  final PageTranslateSettingGlitch setting;
  final String target;
  final String assistant;
  final Set<String> names;

  final _done = <int, bool>{};

  bool done(Chapter chapter, Manga manga) =>
      _done[chapter.id!] ??= names.contains(
        downloadTranslationMarkerNameGlitch(
          chapter.id!,
          source: setting.resolvedSource(manga.lang),
          target: target,
          ocr: setting.ocr,
          assistant: assistant,
          compatible: setting.compatible,
          consistencySummary: setting.effectiveConsistencySummary,
        ),
      );
}

final downloadTranslationMarksProviderGlitch = FutureProvider.autoDispose
    .family<DownloadTranslationMarksGlitch?, int>((ref, mangaId) async {
      final version = downloadTranslationMarkedGlitch.value;
      void changed() {
        if (downloadTranslationMarkedGlitch.value != version) {
          ref.invalidateSelf();
        }
      }

      downloadTranslationMarkedGlitch.addListener(changed);
      ref.onDispose(
        () => downloadTranslationMarkedGlitch.removeListener(changed),
      );
      final setting = ref
          .watch(effectivePageTranslateProviderGlitch(mangaId))
          .asData
          ?.value;
      if (setting == null) return null;
      final target = setting.resolvedTarget(ref.watch(l10nLocaleStateProvider));
      if (setting.usesAssistant) {
        final config = ref
            .watch(remoteUpscaleConfigProviderGlitch)
            .asData
            ?.value;
        if (config == null || config.url.trim().isEmpty) return null;
      }
      if (setting.useAssistant) {
        assistantModelChangedGlitch.addListener(ref.invalidateSelf);
        ref.onDispose(
          () => assistantModelChangedGlitch.removeListener(ref.invalidateSelf),
        );
      }
      if (setting.cloudTranslator) {
        ref.watch(aiApiProviderGlitch);
        AiApiKeysGlitch.changed.addListener(ref.invalidateSelf);
        ref.onDispose(
          () => AiApiKeysGlitch.changed.removeListener(ref.invalidateSelf),
        );
      }
      final assistant = await downloadTranslationContextGlitch(
        setting,
        cachedOnly: true,
      );
      final dir = Directory(
        '${(await getApplicationSupportDirectory()).path}/glitch_translate/chapters-v2',
      );
      if (!await dir.exists()) {
        return DownloadTranslationMarksGlitch(setting, target, assistant, {});
      }
      return DownloadTranslationMarksGlitch(setting, target, assistant, {
        await for (final entry in dir.list()) p.basename(entry.path),
      });
    });

class ChapterTranslateMarkGlitch extends ConsumerStatefulWidget {
  const ChapterTranslateMarkGlitch({
    super.key,
    required this.chapter,
    required this.manga,
  });
  final Chapter chapter;
  final Manga manga;

  @override
  ConsumerState<ChapterTranslateMarkGlitch> createState() =>
      _ChapterTranslateMarkGlitchState();
}

class _ChapterTranslateMarkGlitchState
    extends ConsumerState<ChapterTranslateMarkGlitch> {
  DownloadTranslateProgressGlitch? _progress;

  DownloadTranslateProgressGlitch? get _current =>
      downloadTranslateStatesGlitch.value[widget.chapter.id];

  void _changed() {
    final next = _current;
    if (next != _progress) setState(() => _progress = next);
  }

  @override
  void initState() {
    super.initState();
    _progress = _current;
    downloadTranslateStatesGlitch.addListener(_changed);
  }

  @override
  void didUpdateWidget(ChapterTranslateMarkGlitch oldWidget) {
    super.didUpdateWidget(oldWidget);
    _progress = _current;
  }

  @override
  void dispose() {
    downloadTranslateStatesGlitch.removeListener(_changed);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final chapter = widget.chapter;
    final manga = widget.manga;
    if (manga.itemType != ItemType.manga || chapter.id == null) {
      return const SizedBox.shrink();
    }
    final marks = ref
        .watch(downloadTranslationMarksProviderGlitch(manga.id!))
        .asData
        ?.value;
    final ko = context.koGlitch;
    final tokens = context.shiori;
    final c = tokens.color;
    final Color color;
    final String label;
    final progress = _progress;
    switch (progress?.state) {
      case DownloadTranslateStateGlitch.running:
        color = c.newChapter.foreground;
        label = ko ? '번역 중' : 'Translating';
      case DownloadTranslateStateGlitch.failed:
      case DownloadTranslateStateGlitch.paused:
        color = c.error.foreground;
        label = ko ? '번역 실패' : 'Translation failed';
      case null:
      case DownloadTranslateStateGlitch.queued:
        if (marks?.done(chapter, manga) != true) {
          return const SizedBox.shrink();
        }
        color = c.completed.foreground;
        label = ko ? '번역됨' : 'Translated';
    }
    return Row(
      children: [
        const Text(' · '),
        Icon(
          Symbols.translate_rounded,
          fill: 1,
          size: tokens.scaled(16),
          color: color,
          semanticLabel: label,
        ),
        if (progress
            case (
              state: DownloadTranslateStateGlitch.running,
              :final done,
              :final total,
              error: _,
            )
            when total > 0)
          Text(' $done/$total'),
      ],
    );
  }
}
