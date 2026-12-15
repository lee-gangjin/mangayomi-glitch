import 'package:mangayomi/glitch/repositories/page_translation_cache_glitch.dart';

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shiori/shiori.dart';
import 'package:mangayomi/glitch/services/isolate_service_glitch.dart';
import 'package:mangayomi/glitch/services/translate/download_translate_glitch.dart';
import 'package:mangayomi/glitch/services/translate/page_translate_glitch.dart';
import 'package:mangayomi/glitch/services/upscale/remote_upscale_glitch.dart';
import 'package:mangayomi/glitch/utils/locale_glitch.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/services/downloaded_chapter.dart';
import 'package:mangayomi/utils/log/logger.dart';
import 'package:mangayomi/glitch/utils/toast_glitch.dart';
import 'package:material_ui/material_ui.dart';

List<ShioriMenuItem> pretranslateMenuItemsGlitch(
  BuildContext context,
  Chapter chapter,
) => [
  if (chapter.manga.value?.itemType == ItemType.manga)
    ShioriMenuItem(
      label: context.koGlitch ? '미리 번역' : 'Translate ahead',
      icon: Symbols.translate_rounded,
      onSelected: () => unawaited(pretranslateChapterGlitch(context, chapter)),
    ),
];

Future<void> pretranslateChapterGlitch(
  BuildContext context,
  Chapter chapter, {
  Future<DownloadedChapter?> Function(Chapter) find = findDownloadedChapter,
}) async {
  final id = chapter.id;
  final manga = chapter.manga.value;
  if (id == null ||
      manga == null ||
      downloadTranslateJobsGlitch.containsKey(id) ||
      downloadTranslateOwnersGlitch.containsKey(id)) {
    return;
  }
  final ko = context.koGlitch;
  final container = ProviderScope.containerOf(context);
  final name = chapter.name ?? '';
  final cancellation = GlitchRequestCancellation();
  downloadTranslateOwnersGlitch[id] = cancellation;
  try {
    final setting = titlePageTranslateGlitch(
      await container.read(
        pageTranslateOverrideProviderGlitch(manga.id!).future,
      ),
      await container.read(pageTranslateProviderGlitch.future),
    );
    if (!setting.enabled ||
        setting.translator == PageTranslateSettingGlitch.translatorPlatform) {
      botToast(
        ko ? '이 작품의 오버레이 번역이 꺼져 있거나 번역 수단이 기본입니다.' : 'Overlay translation is off or the translator is Default for this title.',
      );
      return;
    }
    final assistant = setting.usesAssistant
        ? (await RemoteUpscaleConfigStoreGlitch.read()).url.trim()
        : setting.translator;
    if (assistant.isEmpty) {
      botToast(ko ? '글리치 어시스턴트 주소가 없습니다.' : 'No Glitch Assistant address.');
      return;
    }
    final contextKey = await downloadTranslationContextGlitch(setting);
    final downloaded = await find(chapter);
    cancellation.throwIfCancelled();
    if (downloaded == null) {
      botToast(ko ? '다운로드된 페이지가 없습니다.' : 'No downloaded pages.');
      return;
    }
    final locale = container.read(l10nLocaleStateProvider);
    if (setting.resolvedSource(manga.lang) == setting.resolvedTarget(locale)) {
      return;
    }
    downloadTranslateJobsGlitch[id] = (
      cancel: cancellation.cancel,
      retry: null,
    );
    downloadTranslateStateGlitch(id, DownloadTranslateStateGlitch.running);
    final owner = pageCacheOwnerGlitch(chapter);
    final cacheVersion = pageTranslationCacheGlitch.version(owner);
    await translateDownloadedChapterGlitch(
      chapter: chapter,
      downloaded: downloaded,
      setting: setting,
      locale: locale,
      archivePages: zipPagesGlitch,
      translate: translatePageGlitch,
      cancellation: cancellation,
    );
    cancellation.throwIfCancelled();
    if (await downloadTranslationContextGlitch(setting) != contextKey) {
      throw const GlitchRequestCancelled();
    }
    final marker = await downloadTranslationMarkerGlitch(
      id,
      source: setting.resolvedSource(manga.lang),
      target: setting.resolvedTarget(locale),
      ocr: setting.ocr,
      assistant: contextKey,
      compatible: setting.compatible,
      consistencySummary: setting.effectiveConsistencySummary,
    );
    cancellation.throwIfCancelled();
    await markDownloadTranslationGlitch(marker, owner, cacheVersion);
    downloadTranslateStateGlitch(id, null);
  } on GlitchRequestCancelled {
    downloadTranslateStateGlitch(id, null);
  } catch (error) {
    downloadTranslateStateGlitch(
      id,
      DownloadTranslateStateGlitch.failed,
      error: error,
    );
    AppLogger.log(
      'Glitch translate ahead: $name: $error',
      logLevel: LogLevel.warning,
    );
  } finally {
    downloadTranslateJobsGlitch.remove(id);
    downloadTranslateOwnersGlitch.remove(id);
  }
}
