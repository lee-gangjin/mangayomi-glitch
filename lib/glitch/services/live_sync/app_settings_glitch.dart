import 'package:mangayomi/glitch/providers/browse_layout_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/title_settings_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/e2ee_secrets_glitch.dart';
import 'package:mangayomi/glitch/services/translate/ai_api_glitch.dart';
import 'package:mangayomi/glitch/services/translate/page_translate_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/extension_preferences_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/extended_app_settings_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/glitch_options_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/installed_extensions_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/more_app_settings_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/setting_entries_glitch.dart';
export 'package:mangayomi/glitch/services/live_sync/extended_app_settings_glitch.dart'
    show liveSyncExtendedSettingGroupsGlitch;

import 'dart:convert';

import 'package:collection/collection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/glitch/services/upscale/remote_upscale_glitch.dart';
import 'package:mangayomi/modules/more/providers/algorithm_weights_state_provider.dart';
import 'package:mangayomi/providers/browse_state_provider.dart';
import 'package:mangayomi/providers/general_state_provider.dart';
import 'package:mangayomi/modules/more/settings/general/providers/doh_provider_notifier.dart';
import 'package:mangayomi/glitch/services/reader_keys_glitch.dart';

const liveSyncSettings2GroupsGlitch = {
  'library_settings',
  'download_settings',
  'upscale_options',
  'video_enhance',
  'novel_defaults',
  'extension_reading',
  'extension_upscale',
  'extension_exit',
  'installed_extensions',
};

const liveSyncSettingGroupsGlitch = {
  ...liveSyncExtendedSettingGroupsGlitch,
  ...liveSyncSettings2GroupsGlitch,
  'extension_preferences',
  'sync_interval',
  'general_settings',
  'browse_settings',
};

bool liveSyncSettings2KeyGlitch(String key) =>
    liveSyncMoreSettingKeysGlitch.contains(key) ||
    liveSyncGlitchOptionKeysGlitch.contains(key) ||
    key == 'installed_extensions';

String liveSyncSettingGroupGlitch(String key) => switch (key) {
  _ when key.startsWith('client.title_translate.') => 'title_ocr',
  _ when key.startsWith('title_ocr.') => 'title_ocr',
  _ when key.startsWith('title_upscale.') => 'title_upscale',
  _ when key.startsWith('extension.') => 'extension_preferences',
  _ when settingEntryGroupGlitch(key) != null => settingEntryGroupGlitch(key)!,
  _ when key.startsWith('appearance.') => 'appearance_settings',
  _ when key.startsWith('reader.') => 'reader_settings',
  _ when key.startsWith('novel_reader.') => 'novel_reader_settings',
  _ when key.startsWith('player.') => 'player_settings',
  _ when key.startsWith('general.') => 'general_settings',
  _ when key.startsWith('browse.') => 'browse_settings',
  e2eeAssistantKeyGlitch => 'assistant',
  'client.ai_api' => 'ai_api',
  _ when key.startsWith(e2eeApiKeyPrefixGlitch) => 'ai_api',
  'client.browse_swap_popular_latest' => 'browse_settings',
  'client.novel_tts_auto_next' ||
  'client.novel_tts_next_delay_seconds' ||
  'client.novel_paragraph_spacing' => 'novel_reader_settings',
  'client.page_translate_translator' ||
  'client.page_translate_options' => 'page_translate',
  _ when key.startsWith('library.') => 'library_settings',
  _ when key.startsWith('download.') => 'download_settings',
  'client.video_enhance' => 'video_enhance',
  'download_upscale' => 'upscale_options',
  'installed_extension_versions' => 'installed_extensions',
  _ => key,
};

Map<String, dynamic> liveSyncAppSettingsGlitch(Settings s) => {
  ...liveSyncExtendedAppSettingsGlitch(s),
  ...liveSyncMoreAppSettingsGlitch(s),
  'general.autoLibraryUpdateInterval': s.autoLibraryUpdateInterval ?? 0,
  'general.autoLibraryUpdateWifiOnly': s.autoLibraryUpdateWifiOnly ?? true,
  'general.customDns': s.customDns ?? '',
  'general.doHEnabled': s.doHEnabled ?? false,
  'general.doHProviderId': s.doHProviderId ?? 0,
  'general.customDohUrl': s.customDohUrl ?? '',
  'general.cfProxyUrl': s.cfProxyUrl ?? '',
  'general.userAgent': s.userAgent ?? Settings().userAgent!,
  'general.enableDiscordRpc': s.enableDiscordRpc ?? true,
  'general.hideDiscordRpcInIncognito': s.hideDiscordRpcInIncognito ?? true,
  'general.rpcShowReadingWatchingProgress':
      s.rpcShowReadingWatchingProgress ?? true,
  'general.rpcShowTitle': s.rpcShowTitle ?? true,
  'general.rpcShowCoverImage': s.rpcShowCoverImage ?? true,
  'general.showNavDoubleTapTooltip': s.showNavDoubleTapTooltip ?? true,
  'general.algorithmWeights': (s.algorithmWeights ?? AlgorithmWeights())
      .toJson(),
  'browse.checkForExtensionUpdates': s.checkForExtensionUpdates ?? true,
  'browse.autoExtensionsUpdates': s.autoExtensionsUpdates ?? false,
  'browse.developerMode': s.developerMode ?? false,
  'browse.onlyIncludePinnedSources': s.onlyIncludePinnedSources ?? false,
  'browse.showNSFW': s.showNSFW ?? false,
  'browse.mangaExtensionsRepo': (s.mangaExtensionsRepo ?? <Repo>[])
      .map(
        (r) => {
          "name": r.name ?? "",
          "website": r.website ?? "",
          "jsonUrl": r.jsonUrl ?? "",
          "hidden": r.hidden ?? false,
        },
      )
      .toList(),
  'browse.animeExtensionsRepo': (s.animeExtensionsRepo ?? <Repo>[])
      .map(
        (r) => {
          "name": r.name ?? "",
          "website": r.website ?? "",
          "jsonUrl": r.jsonUrl ?? "",
          "hidden": r.hidden ?? false,
        },
      )
      .toList(),
  'browse.novelExtensionsRepo': (s.novelExtensionsRepo ?? <Repo>[])
      .map(
        (r) => {
          "name": r.name ?? "",
          "website": r.website ?? "",
          "jsonUrl": r.jsonUrl ?? "",
          "hidden": r.hidden ?? false,
        },
      )
      .toList(),
};

bool validLiveSyncSettingGlitch(String key, dynamic value) {
  if (key.startsWith('title_ocr.') ||
      key.startsWith('title_upscale.') ||
      key.startsWith('client.title_translate.')) {
    return validTitleSettingGlitch(key, value);
  }
  if (key.startsWith('extension.')) {
    return validExtensionPreferenceGlitch(key, value);
  }
  if (settingEntryGroupGlitch(key) != null) {
    return validSettingEntryGlitch(key, value);
  }
  if (key.startsWith(e2eeSecretPrefixGlitch)) {
    return validE2eeEnvelopeGlitch(value);
  }
  bool integer(dynamic n, int min, int max) => n is int && n >= min && n <= max;
  bool text(dynamic s, int max) =>
      s is String &&
      utf8.encode(s).length <= max &&
      !s.contains(RegExp(r'[\x00\r\n]'));
  bool url(dynamic s, {bool empty = false, bool https = false}) {
    if (!text(s, 2048)) return false;
    if (s == '') return empty;
    final uri = Uri.tryParse(s as String);
    return uri != null &&
        uri.host.isNotEmpty &&
        uri.userInfo.isEmpty &&
        (uri.scheme == 'https' || (!https && uri.scheme == 'http'));
  }

  switch (key) {
    case 'browse.layout':
      return validBrowseLayoutGlitch(value);
    case 'manga_upscale':
      return value is String &&
          const {
            'off',
            'waifu2x',
            'anime4k',
            'realcugan',
            'realesrgan',
            'mangajanai',
            'illustrationjanai',
            'janaiSpan',
          }.contains(value);
    case 'client.novel_tts_auto_next':
      return value is bool;
    case 'client.novel_tts_next_delay_seconds':
      return value is int && value >= 0 && value <= 10;
    case 'client.novel_paragraph_spacing':
      return value is int && value >= 0 && value <= 40;
    case 'client.page_translate_options':
      return value is Map &&
          value.length == 2 &&
          value['compatible'] is bool &&
          value['consistencySummary'] is bool;
    case 'client.page_translate_translator':
      return PageTranslateSettingGlitch.translators.contains(value);
    case 'client.ai_api':
      return validAiApiSettingGlitch(value);
    case 'client.hide_chapter_number_notice':
    case 'client.browse_swap_popular_latest':
    case 'hide_recommendations_and_related':
    case 'smooth_page_transition':
    case 'sni_fragmentation':
    case 'ignore_certificate_errors':
    case 'general.autoLibraryUpdateWifiOnly':
    case 'general.doHEnabled':
    case 'general.enableDiscordRpc':
    case 'general.hideDiscordRpcInIncognito':
    case 'general.rpcShowReadingWatchingProgress':
    case 'general.rpcShowTitle':
    case 'general.rpcShowCoverImage':
    case 'general.showNavDoubleTapTooltip':
    case 'browse.checkForExtensionUpdates':
    case 'browse.autoExtensionsUpdates':
    case 'browse.developerMode':
    case 'browse.onlyIncludePinnedSources':
    case 'browse.showNSFW':
      return value is bool;
    case 'sync_interval':
      return value is Map &&
          value.length == 2 &&
          value['enabled'] is bool &&
          integer(value['minutes'], 1, 1440);
    case 'library_update':
      return value is Map &&
          value.length == 2 &&
          integer(value['concurrency'], 1, 5) &&
          integer(value['per_source'], 1, 10);
    case 'reader_keys':
      return validReaderKeysSettingGlitch(value);
    case 'page_translate':
      return value is Map &&
          value.length == 4 &&
          value.containsKey('source') &&
          value.containsKey('target') &&
          value['enabled'] is bool &&
          value['assistant'] is bool &&
          (value['source'] == null ||
              PageTranslateSettingGlitch.sources.contains(value['source'])) &&
          (value['target'] == null ||
              PageTranslateSettingGlitch.targets.contains(value['target']));
    case 'remote_upscale':
      return value is Map &&
          value.length == 6 &&
          value['enabled'] is bool &&
          url(value['url'], empty: true) &&
          text(value['token'], 512) &&
          remoteUpscaleFormatsGlitch.contains(value['format']) &&
          integer(value['concurrency'], 1, remoteUpscaleMaxConcurrencyGlitch) &&
          integer(value['mode'], 0, 6);
    case 'general.autoLibraryUpdateInterval':
      return value is int && const {0, 12, 24, 48, 168}.contains(value);
    case 'general.doHProviderId':
      return integer(value, 0, 11) || integer(value, 999, 999);
    case 'general.customDns':
      return text(value, 255);
    case 'general.userAgent':
      return text(value, 2048);
    case 'general.customDohUrl':
      return url(value, empty: true, https: true);
    case 'general.cfProxyUrl':
      return url(value, empty: true);
    case 'general.algorithmWeights':
      return value is Map &&
          value.length == 4 &&
          const [
            'genre',
            'setting',
            'synopsis',
            'theme',
          ].every((key) => integer(value[key], 0, 100));
    case 'browse.mangaExtensionsRepo':
    case 'browse.animeExtensionsRepo':
    case 'browse.novelExtensionsRepo':
      return value is List &&
          value.length <= 100 &&
          utf8.encode(jsonEncode({'value': value})).length <= 131072 &&
          value.every(
            (r) =>
                r is Map &&
                r.length == 4 &&
                text(r['name'], 512) &&
                text(r['website'], 2048) &&
                url(r['jsonUrl']) &&
                r['hidden'] is bool,
          );
    case 'installed_extensions':
      return validLiveSyncInstalledExtensionsGlitch(value);
    case 'installed_extension_versions':
      return validLiveSyncExtensionVersionsGlitch(value);
    default:
      return validLiveSyncExtendedSettingGlitch(key, value) ||
          validLiveSyncMoreSettingGlitch(key, value) ||
          validLiveSyncGlitchOptionGlitch(key, value);
  }
}

Set<String> applyLiveSyncAppSettingsGlitch(
  Settings s,
  Map<String, dynamic> values,
) {
  final before = liveSyncAppSettingsGlitch(s);
  final changed = <String>{};
  for (final entry in values.entries) {
    final key = entry.key, value = entry.value;
    if (!before.containsKey(key) ||
        !validLiveSyncSettingGlitch(key, value) ||
        const DeepCollectionEquality().equals(before[key], value)) {
      continue;
    }
    switch (key) {
      case 'general.autoLibraryUpdateInterval':
        s.autoLibraryUpdateInterval = value as int;
      case 'general.autoLibraryUpdateWifiOnly':
        s.autoLibraryUpdateWifiOnly = value as bool;
      case 'general.customDns':
        s.customDns = value as String;
      case 'general.doHEnabled':
        s.doHEnabled = value as bool;
      case 'general.doHProviderId':
        s.doHProviderId = value as int;
      case 'general.customDohUrl':
        s.customDohUrl = value as String;
      case 'general.cfProxyUrl':
        s.cfProxyUrl = value as String;
      case 'general.userAgent':
        s.userAgent = value as String;
      case 'general.enableDiscordRpc':
        s.enableDiscordRpc = value as bool;
      case 'general.hideDiscordRpcInIncognito':
        s.hideDiscordRpcInIncognito = value as bool;
      case 'general.rpcShowReadingWatchingProgress':
        s.rpcShowReadingWatchingProgress = value as bool;
      case 'general.rpcShowTitle':
        s.rpcShowTitle = value as bool;
      case 'general.rpcShowCoverImage':
        s.rpcShowCoverImage = value as bool;
      case 'general.showNavDoubleTapTooltip':
        s.showNavDoubleTapTooltip = value as bool;
      case 'general.algorithmWeights':
        s.algorithmWeights = AlgorithmWeights.fromJson(
          Map<String, dynamic>.from(value as Map),
        );
      case 'browse.checkForExtensionUpdates':
        s.checkForExtensionUpdates = value as bool;
      case 'browse.autoExtensionsUpdates':
        s.autoExtensionsUpdates = value as bool;
      case 'browse.developerMode':
        s.developerMode = value as bool;
      case 'browse.onlyIncludePinnedSources':
        s.onlyIncludePinnedSources = value as bool;
      case 'browse.showNSFW':
        s.showNSFW = value as bool;
      case 'browse.mangaExtensionsRepo':
        s.mangaExtensionsRepo = (value as List)
            .map((r) => Repo.fromJson(Map<String, dynamic>.from(r as Map)))
            .toList();
      case 'browse.animeExtensionsRepo':
        s.animeExtensionsRepo = (value as List)
            .map((r) => Repo.fromJson(Map<String, dynamic>.from(r as Map)))
            .toList();
      case 'browse.novelExtensionsRepo':
        s.novelExtensionsRepo = (value as List)
            .map((r) => Repo.fromJson(Map<String, dynamic>.from(r as Map)))
            .toList();
    }
    applyLiveSyncExtendedSettingGlitch(s, key, value);
    applyLiveSyncMoreSettingGlitch(s, key, value);
    changed.add(key);
  }
  return changed;
}

void refreshLiveSyncAppSettingsGlitch(Ref ref, Set<String> changed) {
  for (final key in changed) {
    refreshLiveSyncExtendedSettingGlitch(ref, key);
    refreshLiveSyncMoreSettingGlitch(ref, key);
    switch (key) {
      case 'general.autoLibraryUpdateInterval':
        ref.invalidate(autoLibraryUpdateIntervalStateProvider);
      case 'general.autoLibraryUpdateWifiOnly':
        ref.invalidate(autoLibraryUpdateWifiOnlyStateProvider);
      case 'general.customDns':
        ref.invalidate(customDnsStateProvider);
      case 'general.doHEnabled':
        ref.invalidate(doHProviderStateProvider);
      case 'general.doHProviderId':
        ref.invalidate(doHProviderStateProvider);
      case 'general.customDohUrl':
        ref.invalidate(doHProviderStateProvider);
      case 'general.cfProxyUrl':
        ref.invalidate(doHProviderStateProvider);
      case 'general.userAgent':
        ref.invalidate(userAgentStateProvider);
      case 'general.enableDiscordRpc':
        ref.invalidate(enableDiscordRpcStateProvider);
      case 'general.hideDiscordRpcInIncognito':
        ref.invalidate(hideDiscordRpcInIncognitoStateProvider);
      case 'general.rpcShowReadingWatchingProgress':
        ref.invalidate(rpcShowReadingWatchingProgressStateProvider);
      case 'general.rpcShowTitle':
        ref.invalidate(rpcShowTitleStateProvider);
      case 'general.rpcShowCoverImage':
        ref.invalidate(rpcShowCoverImageStateProvider);
      case 'general.showNavDoubleTapTooltip':
        ref.invalidate(showNavDoubleTapTooltipStateProvider);
      case 'general.algorithmWeights':
        ref.invalidate(algorithmWeightsStateProvider);
      case 'browse.checkForExtensionUpdates':
        ref.invalidate(checkForExtensionsUpdateStateProvider);
      case 'browse.autoExtensionsUpdates':
        ref.invalidate(autoUpdateExtensionsStateProvider);
      case 'browse.developerMode':
        ref.invalidate(developerModeStateProvider);
      case 'browse.onlyIncludePinnedSources':
        ref.invalidate(onlyIncludePinnedSourceStateProvider);
      case 'browse.showNSFW':
        ref.invalidate(showNSFWStateProvider);
      case 'browse.mangaExtensionsRepo':
        ref.invalidate(extensionsRepoStateProvider(ItemType.manga));
      case 'browse.animeExtensionsRepo':
        ref.invalidate(extensionsRepoStateProvider(ItemType.anime));
      case 'browse.novelExtensionsRepo':
        ref.invalidate(extensionsRepoStateProvider(ItemType.novel));
    }
  }
}
