import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:shiori/shiori.dart';
import 'package:mangayomi/glitch/modules/anime/subtitle_translation_player_glitch.dart';
import 'package:mangayomi/glitch/modules/reader_common/page_translate_settings_glitch.dart';
import 'package:mangayomi/glitch/services/translate/ai_api_glitch.dart';
import 'package:mangayomi/glitch/services/translate/subtitle_document_glitch.dart';
import 'package:mangayomi/glitch/utils/locale_glitch.dart';
import 'package:mangayomi/glitch/utils/toast_glitch.dart';

class SubtitleTranslationTilesGlitch extends StatelessWidget {
  const SubtitleTranslationTilesGlitch({
    super.key,
    required this.player,
    required this.mediaIdentity,
    this.headers = const {},
  });
  final Player player;
  final String mediaIdentity;
  final Map<String, String> headers;

  @override
  Widget build(BuildContext context) {
    final translation = subtitleTranslationPlayerGlitch(player);
    final ko = context.koGlitch;
    String modeName(SubtitleTranslationModeGlitch mode) => switch (mode) {
      SubtitleTranslationModeGlitch.off => ko ? '끄기' : 'Off',
      SubtitleTranslationModeGlitch.translated =>
        ko ? '번역만' : 'Translation only',
      SubtitleTranslationModeGlitch.bilingual =>
        ko ? '원문과 번역' : 'Original and translation',
    };
    String providerName(String value) => switch (value) {
      'claude' => 'Claude',
      aiApiCompatibleGlitch => ko ? 'OpenAI 호환' : 'OpenAI compatible',
      _ => 'OpenAI',
    };
    return ListenableBuilder(
      listenable: translation,
      builder: (context, _) => Column(
        children: [
          ShioriSettingRow(
            title: ko ? 'AI 자막 번역' : 'AI subtitle translation',
            trailing: Text(modeName(translation.mode)),
            subtitle: translation.loading
                ? (ko ? '불러오는 중' : 'Loading')
                : translation.error == null
                ? null
                : switch (translation.error) {
                    FormatException(message: 'subtitle_track_unselected') =>
                      ko ? '선택한 자막 없음' : 'No subtitle selected',
                    FormatException(message: 'subtitle_text_unavailable') =>
                      ko ? '텍스트 자막 없음' : 'No text subtitles',
                    _ => ko ? '자막 번역 실패' : 'Subtitle translation failed',
                  },
            onTap: () async {
              final mode =
                  await showShioriChoice<SubtitleTranslationModeGlitch>(
                    context,
                    title: ko ? 'AI 자막 번역' : 'AI subtitle translation',
                    selected: translation.mode,
                    options: [
                      for (final value in SubtitleTranslationModeGlitch.values)
                        ShioriChoice(value, modeName(value)),
                    ],
                  );
              if (mode == null) return;
              try {
                await translation.setMode(
                  mode,
                  headers: headers,
                  mediaIdentity: mediaIdentity,
                );
              } catch (_) {
                if (context.mounted) toastSaveFailedGlitch(context);
              }
            },
          ),
          ShioriSettingRow(
            title: ko ? '번역 제공자' : 'Translation provider',
            trailing: Text(providerName(translation.provider)),
            onTap: () async {
              final value = await showShioriChoice<String>(
                context,
                title: ko ? '번역 제공자' : 'Translation provider',
                selected: translation.provider,
                options: [
                  for (final provider in aiApiProvidersGlitch)
                    ShioriChoice(provider, providerName(provider)),
                ],
              );
              if (value == null || value == translation.provider) return;
              await translation.stop();
              translation.provider = value;
              translation.refresh();
            },
          ),
          for (final original in [true, false])
            ShioriSettingRow(
              title: original
                  ? (ko ? '원문 언어' : 'Source language')
                  : (ko ? '번역 언어' : 'Target language'),
              trailing: Text(
                (original ? translation.source : translation.target) == 'auto'
                    ? (ko ? '자동' : 'Automatic')
                    : PageTranslateTilesGlitch.languageLabel(
                        original ? translation.source : translation.target,
                        ko,
                      ),
              ),
              onTap: () async {
                final value = await showShioriChoice<String>(
                  context,
                  title: original
                      ? (ko ? '원문 언어' : 'Source language')
                      : (ko ? '번역 언어' : 'Target language'),
                  selected: original ? translation.source : translation.target,
                  options: [
                    if (original) ShioriChoice('auto', ko ? '자동' : 'Automatic'),
                    for (final language in [
                      'ko',
                      'en',
                      'ja',
                      'zh',
                      'es',
                      'fr',
                      'de',
                      'pt',
                      'ru',
                      'id',
                      'vi',
                      'th',
                      'ar',
                    ])
                      ShioriChoice(
                        language,
                        PageTranslateTilesGlitch.languageLabel(language, ko),
                      ),
                  ],
                );
                if (value == null) return;
                await translation.stop();
                if (original) {
                  translation.source = value;
                } else {
                  translation.target = value;
                }
                translation.refresh();
              },
            ),
          if (translation.error != null &&
              translation.mode != SubtitleTranslationModeGlitch.off)
            ShioriSettingRow(
              title: ko ? '다시 시도' : 'Retry',
              onTap: translation.retry,
            ),
        ],
      ),
    );
  }
}
