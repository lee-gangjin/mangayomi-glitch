import 'package:mangayomi/utils/extensions/others.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shiori/shiori.dart';
import 'package:mangayomi/glitch/services/translate/device_ocr_glitch.dart';
import 'package:mangayomi/glitch/services/upscale/model_store_glitch.dart';
import 'package:mangayomi/glitch/services/upscale/upscale_glitch.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:mangayomi/utils/error_toast.dart';

import 'dart:io';

import 'package:mangayomi/glitch/modules/manga/reader/neural_engine_tile_glitch.dart';
import 'package:mangayomi/glitch/providers/neural_engine_glitch.dart';

class ModelSettingsScreenGlitch extends ConsumerWidget {
  const ModelSettingsScreenGlitch({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ko = Localizations.localeOf(context).languageCode == 'ko';
    final models = ref.watch(installedUpscaleModelsProviderGlitch);
    ref.watch(upscaleModelChangesProviderGlitch);
    final store = UpscaleModelStoreGlitch.instance;
    return Scaffold(
      appBar: AppBar(title: Text(ko ? '모델 설정' : 'Model settings')),
      body: ListView(
        padding: pageInsets(context),
        children: [
          ShioriSettingsGroup(
            title: Platform.isAndroid
                ? (ko ? 'GPU·CPU 업스케일 모델' : 'GPU/CPU upscale models')
                : (ko ? '업스케일 모델' : 'Upscale models'),
            children: [
              for (final mode in MangaUpscaleModeGlitch.values)
                if (mode.hasModel)
                  _row(
                    context,
                    ref,
                    mode.nativeMode,
                    mode.title(ko),
                    mode.nonCommercial
                        ? (ko
                              ? '\n비상업적 사용 (CC BY-NC 4.0)'
                              : '\nNon-commercial use (CC BY-NC 4.0)')
                        : '',
                    models,
                    store,
                  ),
              if (models.hasError)
                ShioriSettingRow(
                  title: ko ? '모델 목록을 불러오지 못했습니다' : 'Could not load models',
                  onTap: () =>
                      ref.invalidate(installedUpscaleModelsProviderGlitch),
                ),
            ],
          ),
          if (deviceOcrPlatformGlitch)
            ShioriSettingsGroup(
              title: ko ? 'OCR 모델' : 'OCR models',
              children: [
                _row(
                  context,
                  ref,
                  deviceOcrModelModeGlitch,
                  'PP-OCRv5 + Hayai OCR Nova',
                  '\nApache-2.0',
                  models,
                  store,
                ),
              ],
            ),
          if (NeuralEngineGlitch.android && NeuralEngineGlitch.bundle)
            ShioriSettingsGroup(
              title: NeuralEngineGlitch.platform ? 'NPU' : 'GPU',
              children: const [NpuPrepareTileGlitch()],
            ),
        ],
      ),
    );
  }

  Widget _row(
    BuildContext context,
    WidgetRef ref,
    int id,
    String label,
    String note,
    AsyncValue<Set<int>> models,
    UpscaleModelStoreGlitch store,
  ) {
    final ko = Localizations.localeOf(context).languageCode == 'ko';
    final installed = models.value?.contains(id) == true;
    return ShioriSettingRow(
      title: label,
      subtitle:
          '${store.sizeFor(id, installed: installed).formattedFileSize()} · ${store.progress.containsKey(id)
              ? '${(store.progress[id]! * 100).floor()}%'
              : store.preparing.contains(id)
              ? (ko ? '준비 중' : 'Preparing')
              : installed
              ? (ko ? '다운로드됨' : 'Downloaded')
              : (ko ? '다운로드 필요' : 'Not downloaded')}$note',
      trailing: Tooltip(
        message: store.progress.containsKey(id)
            ? (ko ? '취소' : 'Cancel')
            : installed
            ? (ko ? '삭제' : 'Delete')
            : (ko ? '다운로드' : 'Download'),
        child: Icon(
          store.progress.containsKey(id)
              ? Symbols.close_rounded
              : installed
              ? Symbols.delete_rounded
              : Symbols.download_rounded,
        ),
      ),
      onTap: models.hasError || !models.hasValue || store.preparing.contains(id)
          ? null
          : () async {
              if (store.progress.containsKey(id)) {
                store.cancel(id);
                return;
              }
              try {
                if (store.installedModes.contains(id)) {
                  final confirmed = await showShioriConfirm(
                    context,
                    title: ko ? '모델 삭제' : 'Delete model',
                    message: ko
                        ? '$label 모델 파일을 이 기기에서 삭제합니다. 선택 설정은 유지됩니다.'
                        : 'Delete $label model files from this device. Selections are preserved.',
                    confirmLabel: ko ? '삭제' : 'Delete',
                    destructive: true,
                  );
                  if (confirmed == true) await store.remove(id);
                } else {
                  await store.download(id);
                  if (id == deviceOcrModelModeGlitch && Platform.isAndroid) {
                    await store.prepare(id, deviceOcrWarmUpGlitch);
                  }
                }
              } catch (error, stack) {
                if (context.mounted) {
                  toastError(
                    error,
                    stack: stack,
                    source: 'upscale-models',
                    message: error is StateError
                        ? (ko
                              ? '모델을 사용 중입니다. 처리가 끝난 뒤 다시 시도합니다.'
                              : 'Model is in use. Try again after processing finishes.')
                        : (ko
                              ? '모델 작업을 완료하지 못했습니다. 저장 공간과 연결을 확인한 뒤 다시 시도합니다.'
                              : 'Could not complete the model operation. Check storage and connection, then retry.'),
                  );
                }
              }
            },
    );
  }
}
