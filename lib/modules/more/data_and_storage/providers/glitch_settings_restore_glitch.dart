import 'package:mangayomi/providers/cast_assistant_glitch.dart';
import 'package:mangayomi/providers/download_assistant_glitch.dart';
import 'package:mangayomi/services/cast/assistant_relay_glitch.dart';
import 'package:mangayomi/services/download_engine/assistant_transport_glitch.dart';
import 'package:mangayomi/services/translate/ai_api_glitch.dart';
import 'package:mangayomi/providers/grid_extent_glitch.dart';
import 'package:mangayomi/modules/manga/reader/unfolded_margin_glitch.dart';
import 'package:mangayomi/providers/back_dead_zone_glitch.dart';
import 'package:mangayomi/providers/ocr_compute_units_glitch.dart';
import 'package:mangayomi/providers/page_curl_glitch.dart';
import 'package:mangayomi/providers/skip_chapter_page_glitch.dart';
import 'package:mangayomi/providers/tts_engine_glitch.dart';
import 'package:mangayomi/providers/chapter_number_notice_glitch.dart';
import 'package:mangayomi/providers/browse_layout_glitch.dart';
import 'package:mangayomi/services/translate/page_translate_glitch.dart';
import 'package:mangayomi/services/extension_reading_glitch.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderOrFamily;
import 'package:mangayomi/modules/anime/video_enhance_glitch.dart';
import 'package:mangayomi/providers/chrome_options_glitch.dart';
import 'package:mangayomi/providers/seek_hide_glitch.dart';
import 'package:mangayomi/providers/download_ahead_glitch.dart';
import 'package:mangayomi/providers/always_show_bars_glitch.dart';
import 'package:mangayomi/providers/player_input_glitch.dart';
import 'package:mangayomi/services/page_turn_glitch.dart';
import 'package:mangayomi/providers/neural_engine_glitch.dart';
import 'package:mangayomi/providers/download_translate_setting_glitch.dart';
import 'package:mangayomi/providers/ocr_preload_setting_glitch.dart';
import 'package:mangayomi/modules/manga/reader/upscale_prefetch_glitch.dart';
import 'package:mangayomi/modules/manga/reader/translate_prefetch_glitch.dart';
import 'package:mangayomi/modules/more/data_and_storage/providers/glitch_settings_backup_glitch.dart';
import 'package:mangayomi/providers/detail_visibility.dart';
import 'package:mangayomi/services/auto_track_glitch.dart';
import 'package:mangayomi/services/http/sni_fragment_glitch.dart';
import 'package:mangayomi/services/library_update_concurrency_glitch.dart';
import 'package:mangayomi/services/live_sync/settings_glitch.dart';
import 'package:mangayomi/services/novel_defaults_glitch.dart';
import 'package:mangayomi/services/reader_keys_glitch.dart';
import 'package:mangayomi/services/upscale/remote_upscale_glitch.dart';
import 'package:mangayomi/services/upscale/upscale_glitch.dart';
import 'package:mangayomi/services/upscale/upscale_limit_glitch.dart';
import 'package:mangayomi/services/upscale/upscale_options_glitch.dart';
import 'package:mangayomi/services/wireguard/exit_store_glitch.dart';
import 'package:mangayomi/services/wireguard/exit_tunnels_glitch.dart';
import 'package:path_provider/path_provider.dart';

Future<void> restoreGlitchSettingsGlitch(
  Ref ref,
  Map<String, dynamic> backup,
) async {
  final written = await writeGlitchSettingsBackupGlitch(backup);
  if (written.isEmpty) return;
  await ExtensionReadingGlitch.load();
  ref.invalidate(extensionReadingGlitchProvider);
  for (final store in [
    aiApiSettingGlitch,
    CastAssistantGlitch.store,
    DownloadAssistantGlitch.store,
    BackDeadZoneGlitch.store,
    PageCurlSettingGlitch.store,
    SkipChapterPageGlitch.store,
    OcrComputeUnitsGlitch.store,
    OcrComputeUnitsGlitch.decodeStore,
    SeekHideGlitch.store,
    ...ChromeOptionGlitch.stores.values,
    NeuralEngineGlitch.store,
    DownloadTranslateSettingGlitch.store,
    OcrPreloadSettingGlitch.store,
    AlwaysShowBarsGlitch.store,
    PlayerInputGlitch.store,
    DownloadAheadGlitch.novel,
    DownloadAheadGlitch.anime,
  ]) {
    await store.reload();
  }
  await GridExtentGlitch.reload();
  resetAutoTrackSettingsCacheGlitch();
  RemoteUpscaleConfigStoreGlitch.reset();
  await RemoteUpscaleConfigStoreGlitch.read();
  await exitNodesFileGlitch.reload();
  await sourceExitFileGlitch.reload();
  ExitTunnelsGlitch.instance
    ..stopStale()
    ..retain(SourceExitGlitch.current.values.toSet());
  for (final provider in <ProviderOrFamily>[
    aiApiProviderGlitch,
    castAssistantProviderGlitch,
    downloadAssistantProviderGlitch,
    ocrPreloadSettingProviderGlitch,
    mangaUpscaleProviderGlitch,
    mangaUpscaleOverrideProviderGlitch,
    extensionMangaUpscaleProviderGlitch,
    extensionVideoUpscaleProviderGlitch,
    downloadUpscaleProviderGlitch,
    upscaleOptionProviderGlitch,
    upscalePrefetchAmountProviderGlitch,
    translatePrefetchAmountProviderGlitch,
    upscaleLimitGlitchProvider,
    backDeadZoneProviderGlitch,
    pageCurlProviderGlitch,
    skipChapterPageProviderGlitch,
    unfoldedMarginProviderGlitch,
    ocrComputeUnitsProviderGlitch,
    ocrDecodeUnitsProviderGlitch,
    ttsEngineProviderGlitch,
    seekHideProviderGlitch,
    chromeOptionProviderGlitch,
    neuralEngineProviderGlitch,
    downloadTranslateSettingProviderGlitch,
    systemBarsProviderGlitch,
    playerInputProviderGlitch,
    pageTurnGlitchProvider,
    remoteUpscaleConfigProviderGlitch,
    pageTranslateProviderGlitch,
    pageTranslateOverrideProviderGlitch,
    readerKeysConfigGlitchProvider,
    novelDefaultsGlitchProvider,
    libraryUpdateConfigGlitchProvider,
    hideDetailDiscoveryGlitchProvider,
    hideChapterNumberNoticeProviderGlitch,
    browseLayoutProviderGlitch,
    novelDownloadAheadProviderGlitch,
    animeDownloadAheadProviderGlitch,
    videoInterpolationModeProviderGlitch,
    videoUpscaleModeProviderGlitch,
    videoEnhanceProviderGlitch,
    liveSyncSettingsProviderGlitch,
    exitNodesGlitchProvider,
    sourceExitGlitchProvider,
  ]) {
    ref.invalidate(provider);
  }
  ref.read(upscaleLimitGlitchProvider);
  ref.read(novelDefaultsGlitchProvider);
  ref.read(pageTurnGlitchProvider);
  titleReaderSettingsChangedGlitch.value++;
  try {
    await ref
        .read(sniFragmentConfigProvider.notifier)
        .update(
          await SniFragmentConfigStore(getApplicationSupportDirectory).load(),
        );
  } catch (_) {}
}
