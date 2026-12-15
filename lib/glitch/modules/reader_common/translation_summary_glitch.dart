import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/glitch/services/translate/ai_api_glitch.dart';
import 'package:mangayomi/glitch/services/translate/assistant_context_glitch.dart';
import 'package:mangayomi/glitch/services/translate/novel_translate_glitch.dart';
import 'package:mangayomi/glitch/services/translate/page_context_glitch.dart';
import 'package:mangayomi/glitch/services/translate/page_translate_glitch.dart';
import 'package:mangayomi/glitch/services/upscale/remote_upscale_glitch.dart';
import 'package:mangayomi/glitch/utils/locale_glitch.dart';
import 'package:mangayomi/utils/error_toast.dart';

Future<Map<String, String>?> storedTranslationSummaryGlitch(
  Chapter chapter,
  int page,
  bool novel,
  PageTranslateSettingGlitch setting,
  Locale locale,
) async {
  if (!(novel
      ? setting.consistencySummary
      : setting.effectiveConsistencySummary)) {
    return null;
  }
  final source = setting.resolvedSource(chapter.manga.value?.lang);
  final target = setting.resolvedTarget(locale);
  final assistant = RemoteUpscaleConfigStoreGlitch.current;
  if (novel) {
    final context = await novelContextGlitch(
      chapter,
      setting.translator,
      source,
      target,
      assistant.url,
      assistant.token,
      true,
      network: false,
    );
    return context.context?.before(0);
  }
  if (!setting.cloudTranslator && !setting.useAssistant) return null;
  final String providerContext;
  if (setting.cloudTranslator) {
    await aiApiSettingGlitch.load();
    final ai = aiApiSettingGlitch.current;
    providerContext = jsonEncode([
      aiApiTranslateContextGlitch(ai, setting.translator, ai.mangaInstructions),
      sha256
          .convert(utf8.encode(await AiApiKeysGlitch.read(setting.translator)))
          .toString(),
    ]);
  } else {
    final health = await assistantCacheHealthGlitch(
      assistant.url,
      assistant.token,
    );
    if (assistantSummaryModelGlitch(health) == null) return null;
    final manga = chapter.manga.value;
    providerContext = jsonEncode([
      assistant.url.trim(),
      sha256.convert(utf8.encode(assistant.token)).toString(),
      health['translate_model'],
      manga == null ? null : '${manga.source}/${manga.name}',
      assistantExplicitContextGlitch(health),
    ]);
  }
  return PageContextGlitch.forChapter(chapter, [
    source,
    target,
    providerContext,
    setting.compatible,
  ])?.before(page, skipEmpty: true);
}

class TranslationSummaryTileGlitch extends ConsumerWidget {
  const TranslationSummaryTileGlitch({
    super.key,
    this.chapter,
    this.page = 0,
    this.novel = false,
  });
  final Chapter? chapter;
  final int page;
  final bool novel;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ko = context.koGlitch;
    final setting =
        ref
            .watch(effectivePageTranslateProviderGlitch(chapter?.mangaId))
            .asData
            ?.value ??
        const PageTranslateSettingGlitch();
    return ShioriSettingRow(
      title: ko ? '현재 요약 확인' : 'View current summary',
      icon: Symbols.article_rounded,
      enabled: novel || !setting.compatible,
      onTap: () async {
        if (!context.mounted) return;
        Map<String, String>? snapshot;
        try {
          if (chapter != null) {
            snapshot = await storedTranslationSummaryGlitch(
              chapter!,
              page,
              novel,
              setting,
              Localizations.localeOf(context),
            );
          }
        } catch (error, stack) {
          if (context.mounted) {
            toastError(
              error,
              stack: stack,
              source: 'translation_summary',
              message: ko ? '요약을 불러오지 못했습니다.' : 'Could not load summary.',
            );
          }
          return;
        }
        if (!context.mounted) return;
        await showShioriSheet<void>(
          context,
          title: ko ? '현재 요약 확인' : 'View current summary',
          builder: (_) => TranslationSummaryBodyGlitch(snapshot: snapshot),
        );
      },
    );
  }
}

class TranslationSummaryBodyGlitch extends StatelessWidget {
  const TranslationSummaryBodyGlitch({super.key, this.snapshot});
  final Map<String, String>? snapshot;

  @override
  Widget build(BuildContext context) {
    final ko = context.koGlitch;
    final characters = [
      snapshot?['character_profiles'],
      snapshot?['speech_style'],
    ].whereType<String>().where((text) => text.trim().isNotEmpty).join('\n\n');
    final story = snapshot?['past_story'] ?? '';
    return SingleChildScrollView(
      child: Padding(
        padding: const EdgeInsets.all(ShioriSpace.s16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (characters.isEmpty && story.isEmpty)
              Text(ko ? '저장된 요약이 없습니다.' : 'No saved summary.')
            else ...[
              if (characters.isNotEmpty) ...[
                Text(
                  ko ? '캐릭터' : 'Characters',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: ShioriSpace.s8),
                SelectableText(characters),
                const SizedBox(height: ShioriSpace.s16),
              ],
              if (story.isNotEmpty) ...[
                Text(
                  ko ? '시나리오' : 'Story',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: ShioriSpace.s8),
                SelectableText(story),
              ],
            ],
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: Text(ko ? '닫기' : 'Close'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
