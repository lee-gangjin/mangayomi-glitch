import 'package:mangayomi/glitch/services/live_sync/account_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/app_settings_glitch.dart';

class LiveSyncShareGroupGlitch {
  const LiveSyncShareGroupGlitch(
    this.id,
    this.ko,
    this.en,
    this.keys, {
    this.e2ee = false,
  });
  final String id, ko, en;
  final List<String> keys;
  final bool e2ee;
  String label(bool korean) => korean ? ko : en;
}

const liveSyncShareGroupsGlitch = [
  LiveSyncShareGroupGlitch('library', '글리치 보관함', 'Glitch library', [
    'library_update',
    'client.library_update_hide_toast',
    'client.library_update_refresh_on_open',
    'client.hide_chapter_number_notice',
    'hide_recommendations_and_related',
  ]),
  LiveSyncShareGroupGlitch('reader', '글리치 리더', 'Glitch reader', [
    'reader_keys',
    'novel_defaults',
    'extension_reading',
    'page_translate',
    'title_ocr',
    'title_upscale',
  ]),
  LiveSyncShareGroupGlitch('ai_api', 'AI API', 'AI API', [
    'ai_api',
  ], e2ee: true),
  LiveSyncShareGroupGlitch('assistant', '글리치 어시스턴트', 'Glitch Assistant', [
    'assistant',
  ], e2ee: true),
  LiveSyncShareGroupGlitch('extension_cookies', '확장 쿠키', 'Extension cookies', [
    'extension_cookies',
  ], e2ee: true),
  LiveSyncShareGroupGlitch(
    'app',
    '글리치 플레이어·다운로드·네트워크',
    'Glitch player, downloads and network',
    [
      'video_enhance',
      'sni_fragmentation',
      'ignore_certificate_errors',
      'extension_exit',
    ],
  ),
  LiveSyncShareGroupGlitch('settings', '망가요미 설정', 'Mangayomi settings', [
    'general_settings',
    'appearance_settings',
    'library_settings',
    'download_settings',
    'reader_settings',
    'novel_reader_settings',
    'player_settings',
  ]),
  LiveSyncShareGroupGlitch(
    'browse',
    '탐색 및 저장소 URL',
    'Browse and repository URLs',
    ['browse_settings'],
  ),
  LiveSyncShareGroupGlitch('extensions', '설치된 확장', 'Installed extensions', [
    'installed_extensions',
  ]),
  LiveSyncShareGroupGlitch(
    'extension_preferences',
    '확장기능 변수',
    'Extension preferences',
    ['extension_preferences'],
  ),
];

extension LiveSyncSharedSettingSupportGlitch on LiveSyncAccountGlitch {
  bool supportsSharedSettingGlitch(String key) => switch (key) {
    'video_enhance' => supportsClientSettings,
    'extension_preferences' => supportsExtensionPreferences,
    'manga_upscale' => supportsMangaUpscale,
    'hide_recommendations_and_related' => supportsDetailVisibility,
    'library_update' => supportsLibraryUpdate,
    'extension_upscale' => supportsExtensionUpscale,
    'extension_reading' => supportsExtensionReading,
    'reader_keys' => supportsReaderKeys,
    'title_ocr' || 'title_upscale' => supportsTitleReaderSettings,
    'page_translate' => supportsPageTranslate,
    'remote_upscale' => supportsRemoteUpscale,
    'ai_api' || 'assistant' || 'extension_cookies' => supportsClientSettings,
    _ when key.startsWith('client.') => supportsClientSettings,
    _ when liveSyncSettings2GroupsGlitch.contains(key) => supportsSettings2,
    _ when liveSyncExtendedSettingGroupsGlitch.contains(key) =>
      supportsExtendedSettings,
    _ when liveSyncSettingGroupsGlitch.contains(key) => supportsSettingsGroups,
    _ => true,
  };
}
