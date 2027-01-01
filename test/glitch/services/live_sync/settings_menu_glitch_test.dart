import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/services/live_sync/app_settings_glitch.dart';
import 'package:mangayomi/services/live_sync/client_settings_glitch.dart';
import 'package:mangayomi/services/live_sync/e2ee_cookies_glitch.dart';
import 'package:mangayomi/services/live_sync/e2ee_secrets_glitch.dart';
import 'package:mangayomi/services/live_sync/local_settings_glitch.dart';
import 'package:mangayomi/services/live_sync/settings_glitch.dart';
import 'package:mangayomi/services/live_sync/share_groups_glitch.dart';
import 'package:mangayomi/models/settings.dart';

void main() {
  test('each selection and transmitted setting has exactly one menu owner', () {
    final switches = liveSyncShareGroupsGlitch.expand((g) => g.keys).toList();
    expect(switches.toSet(), liveSyncSettingKeysGlitch);
    expect(switches.length, switches.toSet().length);
    expect(liveSyncShareGroupsGlitch.every((g) => g.keys.length == 1), true);
    final fields = {
      ...liveSyncAppSettingsGlitch(Settings()),
      for (final e in liveSyncClientSettingsGlitch.entries)
        e.key: e.value.fallback,
    };
    for (final e in fields.entries) {
      expect(validLiveSyncSettingGlitch(e.key, e.value), true, reason: e.key);
      expect(liveSyncLocalSettingGlitch(e.key), false, reason: e.key);
      expect(
        switches,
        contains(liveSyncSettingGroupGlitch(e.key)),
        reason: e.key,
      );
    }
    final ownership = {
      'sni_fragmentation': 'sni_fragmentation',
      'ignore_certificate_errors': 'ignore_certificate_errors',
      'novel_defaults': 'novel_defaults',
      'client.library_update_hide_toast': 'client.library_update_hide_toast',
      'client.library_update_refresh_on_open':
          'client.library_update_refresh_on_open',
      'client.hide_chapter_number_notice': 'client.hide_chapter_number_notice',
      'library_update': 'library_update',
      'reader_keys': 'reader_keys',
      'page_translate': 'page_translate',
      'hide_recommendations_and_related': 'hide_recommendations_and_related',
      'installed_extensions': 'installed_extensions',
      'installed_extension_versions': 'installed_extensions',
      'extension.fixture': 'extension_preferences',
      'extension_reading.fixture': 'extension_reading',
      'extension_exit.fixture': 'extension_exit',
      'title_upscale.fixture': 'title_upscale',
      'client.title_translate.fixture': 'title_ocr',
      'client.title_gemini.fixture': 'title_ocr',
      'title_ocr.fixture': 'title_ocr',
      'general.userAgent': 'network_settings',
      'general.autoLibraryUpdateWifiOnly': 'library_schedule',
      'general.libraryUpdateSkipUnread': 'library_schedule',
      'general.algorithmWeights': 'general_settings',
      'appearance.navigationOrder': 'navigation_settings',
      'appearance.tvHomeStyle': 'navigation_settings',
      'appearance.tvHomeGenreRows': 'navigation_settings',
      'library.showUpdatesBadge': 'navigation_badge',
      'client.ai_api': 'ai_models',
      'client.gemini_model': 'ai_models',
      'client.anime_instructions': 'ai_models',
      '${e2eeApiKeyPrefixGlitch}openai': 'ai_api',
      e2eeAssistantKeyGlitch: 'assistant',
      e2eeCookiesKeyGlitch: 'extension_cookies',
      'general.updateProgressAfterReading': 'tracking_settings',
      'general.hideNotificationContent': 'security_settings',
      'general.clearChapterCacheOnAppLaunch': 'storage_settings',
      'general.checkForAppUpdates': 'update_settings',
    };
    for (final e in ownership.entries) {
      expect(liveSyncSettingGroupGlitch(e.key), e.value, reason: e.key);
    }
    expect(liveSyncShareGroupsGlitch.where((g) => g.e2ee).map((g) => g.id), [
      'ai_api',
      'assistant',
      'extension_cookies',
    ]);
  });
}
