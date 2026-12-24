import 'package:mangayomi/glitch/utils/locale_glitch.dart';
import 'package:mangayomi/glitch/services/translate/ai_api_glitch.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/glitch/providers/novel_translation_queue_glitch.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

({String tooltip, Widget icon, List<ShioriMenuItem> items})
novelTranslationStatusGlitch(
  BuildContext context,
  WidgetRef ref,
  Chapter chapter, {
  required String downloaded,
}) {
  final translation = ref.watch(
    novelTranslationQueueProviderGlitch.select(
      (s) =>
          s.asData?.value.where((j) => j.chapterId == chapter.id).firstOrNull,
    ),
  );
  final ko = context.koGlitch;
  final translating =
      translation != null && !translation.finished && translation.error == null;
  final failed = translation?.error != null && translation?.finished != true;
  final tooltip = translating
      ? (ko
            ? '원문 저장됨 · 번역 ${translation.running ? "중" : "대기"}'
            : 'Original saved · translation ${translation.running ? "running" : "queued"}')
      : failed
      ? aiApiErrorTextGlitch(translation!.error!, ko: ko) ??
            (ko ? '원문 저장됨 · 번역 실패' : 'Original saved · translation failed')
      : translation?.finished == true && translation?.error == null
      ? (ko ? '원문·번역 저장됨' : 'Original and translation saved')
      : downloaded;
  final icon = translating
      ? const ShioriLoading.inline()
      : Icon(
          failed ? Symbols.error_rounded : Symbols.check_circle_rounded,
          fill: 1,
          color: context.shiori.color.fgMuted,
        );
  final notifier = ref.read(novelTranslationQueueProviderGlitch.notifier);
  final items = <ShioriMenuItem>[
    if (translating)
      ShioriMenuItem(
        label: ko ? '번역 취소 · 원문 유지' : 'Cancel translation · keep original',
        icon: Symbols.close_rounded,
        onSelected: () => notifier.cancel(chapter.id!),
      ),
    if (translation?.error != null)
      ShioriMenuItem(
        label: ko ? '번역 재시도' : 'Retry translation',
        icon: Symbols.refresh_rounded,
        onSelected: () => notifier.enqueue(translation!),
      ),
  ];
  return (tooltip: tooltip, icon: icon, items: items);
}
