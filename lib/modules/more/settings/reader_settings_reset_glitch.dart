import 'package:mangayomi/utils/locale_glitch.dart';
import 'package:shiori/shiori.dart';
import 'package:mangayomi/services/translate/page_translate_glitch.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/modules/manga/reader/upscale_glitch.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:mangayomi/eval/model/m_bridge.dart';
import 'package:mangayomi/services/live_sync/title_settings_glitch.dart';
import 'package:mangayomi/repositories/manga_repository.dart';

Future<void> resetIndividualReaderSettingsGlitch() async {
  await MangaUpscaleOverrideGlitch.resetAll();
  await PageTranslateOverrideGlitch.resetAll();
  await settingsRepository.update((settings) {
    settings.personalReaderModeList = [];
    settings.personalPageModeList = [];
    settings.autoScrollPages = [];
  });
  await cleanTitleSettingsGlitch((await mangaRepository.getAllIds()).toSet());
}

class ReaderSettingsResetTileGlitch extends ConsumerStatefulWidget {
  const ReaderSettingsResetTileGlitch({super.key});

  @override
  ConsumerState<ReaderSettingsResetTileGlitch> createState() =>
      _ReaderSettingsResetTileGlitchState();
}

class _ReaderSettingsResetTileGlitchState
    extends ConsumerState<ReaderSettingsResetTileGlitch> {
  bool _busy = false;

  @override
  Widget build(BuildContext context) {
    final ko = context.koGlitch;
    final title = ko ? '시리즈별 글리치 설정 초기화' : 'Reset per-series Glitch settings';
    return ShioriSettingRow(
      destructive: true,
      title: title,
      onTap: _busy
          ? null
          : () async {
              final confirmed = await showShioriConfirm(
                context,
                title: title,
                message: ko
                    ? '모든 시리즈의 업스케일·번역·읽기 방식·페이지 방식·자동 스크롤 설정을 초기화합니다. 전역 설정과 읽기 진행도는 유지됩니다.'
                    : 'Resets per-series upscale, translation, reading mode, page mode and auto-scroll settings. Global settings and reading progress are preserved.',
                confirmLabel: ko ? '초기화' : 'Reset',
                cancelLabel: ko ? '취소' : 'Cancel',
                destructive: true,
              );
              if (confirmed != true || !mounted) return;
              setState(() => _busy = true);
              var success = false;
              try {
                await resetIndividualReaderSettingsGlitch();
                success = true;
              } catch (_) {
                success = false;
              } finally {
                if (mounted) {
                  ref.invalidate(mangaUpscaleOverrideProviderGlitch);
                  ref.invalidate(pageTranslateOverrideProviderGlitch);
                  setState(() => _busy = false);
                  botToast(
                    success
                        ? (ko ? '초기화되었습니다.' : 'Settings reset.')
                        : (ko ? '초기화하지 못했습니다.' : 'Could not reset settings.'),
                    second: 4,
                  );
                }
              }
            },
    );
  }
}
