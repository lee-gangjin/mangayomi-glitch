import 'package:mangayomi/glitch/utils/locale_glitch.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/glitch/providers/novel_translation_queue_glitch.dart';
import 'package:mangayomi/glitch/services/translate/download_translate_glitch.dart';
import 'package:mangayomi/glitch/utils/toast_glitch.dart';
import 'package:shiori/shiori.dart';

class NovelTranslationCacheTileGlitch extends ConsumerStatefulWidget {
  const NovelTranslationCacheTileGlitch({super.key, this.mangaId});
  final int? mangaId;

  @override
  ConsumerState<NovelTranslationCacheTileGlitch> createState() =>
      _CacheTileState();
}

class _CacheTileState extends ConsumerState<NovelTranslationCacheTileGlitch> {
  bool _busy = false;

  @override
  Widget build(BuildContext context) {
    final ko = context.koGlitch;
    final title = ko ? '번역 캐시 초기화' : 'Reset translation cache';
    return ShioriSettingRow(
      title: title,
      icon: Symbols.delete_sweep_rounded,
      destructive: true,
      enabled: !_busy,
      trailing: _busy ? toastSpinnerGlitch(context) : null,
      onTap: _busy
          ? null
          : () async {
              final confirmed = await showShioriConfirm(
                context,
                title: title,
                message: widget.mangaId == null
                    ? (ko
                          ? '기기에 저장된 글자 인식 결과와 만화·소설 번역을 삭제하고 진행 중인 소설 번역을 중지합니다. 다운로드한 원문과 번역 설정은 유지됩니다. 다음에 페이지를 열면 다시 인식·번역합니다.'
                          : 'Deletes recognized text and manga and novel translations stored on this device and stops pending novel translations. Downloaded originals and translation settings are kept. Pages are recognized and translated again when reopened.')
                    : (ko
                          ? '이 작품의 소설 번역을 삭제하고 진행 중인 번역을 중지합니다. 다운로드한 원문과 번역 설정은 유지됩니다. 다음에 회차를 열면 다시 번역합니다.'
                          : 'Deletes cached novel translations for this series and stops pending translations. Downloaded originals and translation settings are kept. Chapters translate again when reopened.'),
                confirmLabel: ko ? '초기화' : 'Reset',
                destructive: true,
              );
              if (!confirmed || !mounted) return;
              setState(() => _busy = true);
              try {
                await ref
                    .read(novelTranslationQueueProviderGlitch.notifier)
                    .clearCache(mangaId: widget.mangaId);
                if (widget.mangaId == null) {
                  await clearDownloadTranslationsGlitch();
                }
                if (mounted) {
                  botToast(ko ? '번역 캐시를 초기화했습니다.' : 'Translation cache reset.');
                }
              } catch (_) {
                if (context.mounted) toastSaveFailedGlitch(context);
              } finally {
                if (mounted) setState(() => _busy = false);
              }
            },
    );
  }
}
