import 'dart:io';

import 'package:mangayomi/glitch/services/apple_intelligence_glitch.dart';
import 'package:mangayomi/glitch/utils/locale_glitch.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mangayomi/glitch/modules/reader_common/novel_translation_cache_tile_glitch.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shiori/shiori.dart';
import 'package:mangayomi/glitch/services/translate/page_translate_glitch.dart';
import 'package:mangayomi/glitch/services/translate/ai_api_glitch.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/glitch/utils/toast_glitch.dart';
import 'package:mangayomi/glitch/services/translate/device_ocr_glitch.dart';
import 'package:go_router/go_router.dart';

Future<void> showTranslationSettingsGlitch(BuildContext context, Manga manga) =>
    showShioriSheet<void>(
      context,
      title: context.koGlitch ? '번역 설정' : 'Translation settings',
      builder: (_) => PageTranslateTilesGlitch(
        mangaId: manga.id,
        novel: manga.itemType == ItemType.novel,
      ),
    );

class PageTranslateTilesGlitch extends ConsumerWidget {
  const PageTranslateTilesGlitch({super.key, this.mangaId, this.novel = false})
    : manga = true,
      common = true;
  const PageTranslateTilesGlitch.manga({super.key})
    : mangaId = null,
      novel = false,
      manga = true,
      common = false;
  const PageTranslateTilesGlitch.common({super.key})
    : mangaId = null,
      novel = false,
      manga = false,
      common = true;
  final bool novel, manga, common;
  final int? mangaId;

  static String languageLabel(String code, bool ko) => switch (code) {
    'ko' => ko ? '한국어' : 'Korean',
    'en' => ko ? '영어' : 'English',
    'ja' => ko ? '일본어' : 'Japanese',
    'zh' => ko ? '중국어' : 'Chinese',
    'es' => ko ? '스페인어' : 'Spanish',
    'fr' => ko ? '프랑스어' : 'French',
    'de' => ko ? '독일어' : 'German',
    'pt' => ko ? '포르투갈어' : 'Portuguese',
    'ru' => ko ? '러시아어' : 'Russian',
    'id' => ko ? '인도네시아어' : 'Indonesian',
    'vi' => ko ? '베트남어' : 'Vietnamese',
    'th' => ko ? '태국어' : 'Thai',
    'ar' => ko ? '아랍어' : 'Arabic',
    _ => code,
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ko = context.koGlitch;
    final setting = ref.watch(effectivePageTranslateProviderGlitch(mangaId));
    final value = setting.asData?.value ?? const PageTranslateSettingGlitch();
    final summarySupported = novel
        ? value.translator != PageTranslateSettingGlitch.translatorPlatform
        : value.summarySupported;
    Future<void> save(PageTranslateSettingGlitch next) async {
      try {
        if (mangaId == null) {
          await ref.read(pageTranslateProviderGlitch.notifier).set(next);
        } else {
          await ref
              .read(pageTranslateOverrideProviderGlitch(mangaId!).notifier)
              .set(next);
        }
      } catch (_) {
        if (context.mounted) toastSaveFailedGlitch(context);
      }
    }

    final appLanguage = ko ? '앱 언어' : 'App language';
    return ShioriSettingsGroup(
      footer: novel
          ? (ko
                ? '이 작품에 적용됩니다. 번역은 자동 저장되며, 다운로드한 회차도 이어서 번역합니다.'
                : 'Applies to this series. Translations are saved automatically, including downloaded chapters.')
          : null,
      children: [
        if (manga && mangaId != null)
          ShioriSwitchRow(
            icon: Symbols.translate_rounded,
            title: novel
                ? (ko ? '번역' : 'Translation')
                : (ko ? '오버레이 번역' : 'Overlay translation'),
            value:
                value.enabled &&
                (!novel ||
                    value.translator !=
                        PageTranslateSettingGlitch.translatorPlatform),
            onChanged: !setting.hasValue
                ? null
                : (enabled) => save(
                    value.copyWith(
                      enabled: enabled,
                      translator:
                          novel &&
                              value.translator ==
                                  PageTranslateSettingGlitch.translatorPlatform
                          ? PageTranslateSettingGlitch.translatorAssistant
                          : value.translator,
                    ),
                  ),
          ),
        if (manga && !novel && deviceOcrPlatformGlitch)
          _choiceTile(
            context,
            title: ko ? '글자 인식' : 'Text recognition',
            icon: Symbols.document_scanner_rounded,
            current: value.ocr,
            enabled: setting.hasValue,
            options: [
              ShioriChoice(
                PageTranslateSettingGlitch.ocrPlatform,
                ko ? '기본' : 'Default',
              ),
              ShioriChoice(
                PageTranslateSettingGlitch.assistant('nova'),
                ko ? '글리치 어시스턴트' : 'Glitch Assistant',
              ),
              ShioriChoice(
                PageTranslateSettingGlitch.ocrDevice,
                ko ? '기기 (Nova)' : 'On device (Nova)',
              ),
            ],
            onPicked: (ocr) => save(value.copyWith(ocr: ocr)),
          ),
        if (manga && !novel && !deviceOcrPlatformGlitch)
          ShioriSwitchRow(
            title: ko ? '글리치 어시스턴트' : 'Glitch Assistant',
            value: PageTranslateSettingGlitch.isAssistant(value.ocr),
            onChanged: !setting.hasValue
                ? null
                : (enabled) => save(
                    value.copyWith(
                      ocr: enabled
                          ? PageTranslateSettingGlitch.assistant('nova')
                          : PageTranslateSettingGlitch.ocrPlatform,
                    ),
                  ),
          ),
        if (manga && !novel && deviceOcrPlatformGlitch)
          ShioriSettingRow(
            title: ko ? '모델 설정' : 'Model settings',
            icon: Symbols.deployed_code_rounded,
            onTap: () => context.push('/glitchModels'),
          ),
        if (manga && !novel)
          ShioriSwitchRow(
            title: ko ? '호환번역 요청' : 'Compatible translation requests',
            value: value.compatible,
            onChanged: !setting.hasValue
                ? null
                : (enabled) => save(value.copyWith(compatible: enabled)),
          ),
        if (common)
          ShioriSwitchRow(
            title: ko ? '번역 일관성 요약' : 'Translation consistency summary',
            value: value.consistencySummary && summarySupported,
            onChanged: !setting.hasValue || !summarySupported
                ? null
                : (enabled) =>
                      save(value.copyWith(consistencySummary: enabled)),
          ),
        if (common)
          _choiceTile(
            context,
            title: ko ? '번역 수단' : 'Translator',
            icon: Symbols.smart_toy_rounded,
            current: value.translator,
            enabled: setting.hasValue,
            options: [
              if (!novel)
                ShioriChoice(
                  PageTranslateSettingGlitch.translatorPlatform,
                  ko ? '기본' : 'Default',
                ),
              ShioriChoice(
                PageTranslateSettingGlitch.translatorAssistant,
                ko ? '글리치 어시스턴트' : 'Glitch Assistant',
              ),
              const ShioriChoice('openai', 'OpenAI'),
              const ShioriChoice('claude', 'Claude'),
              ShioriChoice(
                aiApiCompatibleGlitch,
                ko ? 'OpenAI 호환' : 'OpenAI compatible',
              ),
            ],
            onPicked: (translator) =>
                save(value.copyWith(translator: translator)),
          ),
        if (common)
          ShioriSettingRow(
            title: 'AI API',
            icon: Symbols.key_rounded,
            onTap: () => context.push('/glitchAiApi'),
          ),
        if (common)
          _languageTile(
            context,
            title: ko ? '원문 언어' : 'Source language',
            current: value.source,
            auto: ko ? '소스 언어' : 'Source setting',
            codes: PageTranslateSettingGlitch.sources,
            enabled: setting.hasValue,
            onPicked: (code) => save(
              PageTranslateSettingGlitch(
                enabled: value.enabled,
                source: code,
                target: value.target,
                ocr: value.ocr,
                translator: value.translator,
                compatible: value.compatible,
                consistencySummary: value.consistencySummary,
              ),
            ),
          ),
        if (common)
          _languageTile(
            context,
            title: ko ? '번역 언어' : 'Translation language',
            current: value.target,
            auto: appLanguage,
            codes: PageTranslateSettingGlitch.targets,
            enabled: setting.hasValue,
            onPicked: (code) => save(
              PageTranslateSettingGlitch(
                enabled: value.enabled,
                source: value.source,
                target: code,
                ocr: value.ocr,
                translator: value.translator,
                compatible: value.compatible,
                consistencySummary: value.consistencySummary,
              ),
            ),
          ),
        if (novel && mangaId != null)
          NovelTranslationCacheTileGlitch(mangaId: mangaId),
      ],
    );
  }

  Widget _choiceTile(
    BuildContext context, {
    required String title,
    required IconData icon,
    required String current,
    required bool enabled,
    required List<ShioriChoice<String>> options,
    required Future<void> Function(String value) onPicked,
  }) => ShioriSettingRow(
    title: title,
    icon: icon,
    enabled: enabled,
    trailing: Text(
      current == appleIntelligenceGlitch
          ? aiApiErrorTextGlitch(
              const AppleIntelligenceErrorGlitch('unavailable'),
              ko: context.koGlitch,
            )!
          : retiredTranslatorsGlitch.containsKey(current)
          ? aiApiErrorTextGlitch(
              const HttpException('device_translation_unavailable'),
              ko: context.koGlitch,
            )!
          : options
                .firstWhere(
                  (o) => o.value == current,
                  orElse: () => options.first,
                )
                .label,
    ),
    onTap: !enabled
        ? null
        : () async {
            final picked = await showShioriChoice<String>(
              context,
              title: title,
              selected: current,
              options: options,
            );
            if (picked == null || !context.mounted) return;
            await onPicked(picked);
          },
  );

  Widget _languageTile(
    BuildContext context, {
    required String title,
    required String? current,
    required String auto,
    required List<String> codes,
    required bool enabled,
    required Future<void> Function(String? code) onPicked,
  }) {
    final ko = context.koGlitch;
    return ShioriSettingRow(
      title: title,
      icon: Symbols.language_rounded,
      enabled: enabled,
      trailing: Text(current == null ? auto : languageLabel(current, ko)),
      onTap: !enabled
          ? null
          : () async {
              final picked = await showShioriChoice<String>(
                context,
                title: title,
                selected: current ?? '',
                options: [
                  ShioriChoice('', auto),
                  for (final code in codes)
                    ShioriChoice(code, languageLabel(code, ko)),
                ],
              );
              if (picked == null || !context.mounted) return;
              await onPicked(picked.isEmpty ? null : picked);
            },
    );
  }
}
