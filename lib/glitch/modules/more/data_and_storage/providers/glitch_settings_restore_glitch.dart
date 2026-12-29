import 'package:mangayomi/glitch/providers/cast_assistant_glitch.dart';
import 'package:mangayomi/glitch/providers/download_assistant_glitch.dart';
import 'package:mangayomi/glitch/services/auto_track_glitch.dart';
import 'package:mangayomi/glitch/services/cast/assistant_relay_glitch.dart';
import 'package:mangayomi/glitch/services/cast/controller_glitch.dart';
import 'package:mangayomi/glitch/services/download_engine/assistant_transport_glitch.dart';
import 'package:mangayomi/glitch/services/translate/ai_api_glitch.dart';
import 'package:mangayomi/glitch/providers/grid_extent_glitch.dart';
import 'package:mangayomi/glitch/modules/manga/reader/unfolded_margin_glitch.dart';
import 'package:mangayomi/glitch/providers/back_dead_zone_glitch.dart';
import 'package:mangayomi/glitch/providers/ocr_compute_units_glitch.dart';
import 'package:mangayomi/glitch/providers/page_curl_glitch.dart';
import 'package:mangayomi/glitch/providers/skip_chapter_page_glitch.dart';
import 'package:mangayomi/glitch/providers/tts_engine_glitch.dart';
import 'package:mangayomi/glitch/providers/chapter_number_notice_glitch.dart';
import 'package:mangayomi/glitch/providers/browse_layout_glitch.dart';
import 'package:mangayomi/glitch/services/translate/page_translate_glitch.dart';
import 'package:mangayomi/glitch/services/extension_reading_glitch.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderOrFamily;
import 'package:mangayomi/glitch/modules/anime/video_enhance_glitch.dart';
import 'package:mangayomi/glitch/providers/chrome_options_glitch.dart';
import 'package:mangayomi/glitch/providers/seek_hide_glitch.dart';
import 'package:mangayomi/glitch/providers/download_ahead_glitch.dart';
import 'package:mangayomi/glitch/providers/always_show_bars_glitch.dart';
import 'package:mangayomi/glitch/providers/player_input_glitch.dart';
import 'package:mangayomi/glitch/services/page_turn_glitch.dart';
import 'package:mangayomi/glitch/providers/neural_engine_glitch.dart';
import 'package:mangayomi/glitch/providers/download_translate_setting_glitch.dart';
import 'package:mangayomi/glitch/providers/ocr_preload_setting_glitch.dart';
import 'package:mangayomi/glitch/modules/manga/reader/upscale_prefetch_glitch.dart';
import 'package:mangayomi/glitch/modules/manga/reader/translate_prefetch_glitch.dart';
import 'package:mangayomi/glitch/modules/more/data_and_storage/providers/glitch_settings_backup_glitch.dart';
import 'package:mangayomi/glitch/modules/more/settings/detail_visibility_glitch.dart';
import 'package:mangayomi/glitch/services/http/sni_fragment_glitch.dart';
import 'package:mangayomi/glitch/services/library_update_concurrency_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/account_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/device_name_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/e2ee_secrets_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/settings_glitch.dart';
import 'package:mangayomi/glitch/services/novel_defaults_glitch.dart';
import 'package:mangayomi/glitch/services/reader_keys_glitch.dart';
import 'package:mangayomi/glitch/services/upscale/remote_upscale_glitch.dart';
import 'package:mangayomi/glitch/services/upscale/upscale_glitch.dart';
import 'package:mangayomi/glitch/services/upscale/upscale_limit_glitch.dart';
import 'package:mangayomi/glitch/services/upscale/upscale_options_glitch.dart';
import 'package:mangayomi/glitch/services/wireguard/exit_store_glitch.dart';
import 'package:mangayomi/glitch/services/wireguard/exit_tunnels_glitch.dart';
import 'package:path_provider/path_provider.dart';

Future<void> restoreGlitchSettingsGlitch(
  Ref ref,
  Map<String, dynamic> backup,
) async {
  final written = await writeGlitchSettingsBackupGlitch(backup);
  final section = backup['glitch'];
  if (section is Map) {
    for (final entry in section.entries) {
      final name = entry.key, content = entry.value;
      if (name is String &&
          content is String &&
          name.startsWith('${glitchSecurePrefixGlitch}glitch_ai_api_key_')) {
        final provider = name.substring(
          '${glitchSecurePrefixGlitch}glitch_ai_api_key_'.length,
        );
        if (aiApiProvidersGlitch.contains(provider)) {
          await AiApiKeysGlitch.write(provider, content, fromSync: true);
        }
      }
    }
  }
  if (written.isEmpty) return;
  await ExtensionReadingGlitch.load();
  ref.invalidate(extensionReadingGlitchProvider);
  resetAutoTrackSettingsCacheGlitch();
  E2eeSecretsGlitch.reset();
  if (written.contains('glitch_cast_remote.json')) {
    ref.read(castControllerProviderGlitch).resetRemotePreferences();
  }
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
    liveSyncAccountProviderGlitch,
    liveSyncDeviceNameProviderGlitch,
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
