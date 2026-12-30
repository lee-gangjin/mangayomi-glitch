import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/glitch/modules/more/data_and_storage/providers/glitch_settings_backup_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/app_settings_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/client_settings_glitch.dart';

const _device = 'differs by device';
const _undecided = 'undecided';

const _synced = <String, Object>{
  'glitch_manga_upscale': _device,
  'glitch_download_upscale': _device,
  'glitch_upscale_label': _device,
  'glitch_upscale_downloadLabel': _device,
  'glitch_upscale_queue': _device,
  'glitch_upscale_prefetch': _device,
  'glitch_upscale_limit.json': _device,
  'glitch_neural_engine': _device,
  'glitch_extension_manga_upscale.json': _device,
  'glitch_extension_video_upscale.json': _device,
  'glitch_frame_interpolation_mode': _device,
  'glitch_video_upscale_mode': _device,
  'glitch_ocr_preload': _device,
  'glitch_ocr_compute_units': _device,
  'glitch_ocr_decode_units': _device,
  'glitch_tts_engine': _device,
  'glitch_grid_extent': _device,
  'glitch_duo_reader_rail': _device,
  'glitch_live_sync_settings.json': _device,
  'glitch_exit_nodes.json': 'holds server addresses, stays on the device',
  'glitch_translate_prefetch': _undecided,
  'glitch_menu_always': _undecided,
  'glitch_download_translate': _undecided,
  'glitch_system_bars.json': _undecided,
  'glitch_player_input.json': _undecided,
  'glitch_cast_assistant': _undecided,
  'glitch_download_assistant': _undecided,
  'glitch_remote_upscale.json': ['assistant'],
  'glitch_seek_hide': ['client.player_seek_hide'],
  'glitch_page_turn.json': ['client.novel_skip_ltr_animation'],
  'glitch_page_translate': [
    'page_translate',
    'client.page_translate_translator',
    'client.page_translate_options',
  ],
  'glitch_ai_api.json': ['client.ai_api', 'client.anime_instructions'],
  'glitch_reader_keys.json': ['reader_keys'],
  'glitch_novel_defaults.json': [
    'novel_defaults',
    'client.novel_tts_auto_next',
    'client.novel_tts_next_delay_seconds',
    'client.novel_paragraph_spacing',
    'client.novel_navigation_layout',
    'client.novel_tapping_inversion',
    'client.novel_show_navigation_overlay_on_start',
    'client.novel_skip_chapter_page',
    'client.novel_tts_background',
  ],
  'glitch_extension_reading.json': ['extension_reading'],
  'glitch_library_update.json': [
    'library_update',
    'client.library_update_hide_toast',
    'client.library_update_refresh_on_open',
  ],
  'glitch_detail_visibility.json': ['hide_recommendations_and_related'],
  'glitch_chapter_number_notice.json': ['client.hide_chapter_number_notice'],
  'glitch_browse_layout.json': [
    'browse.layout',
    'client.browse_swap_popular_latest',
  ],
  'glitch_network.json': ['sni_fragmentation', 'ignore_certificate_errors'],
  'glitch_download_ahead_novel': ['client.download_ahead_novel'],
  'glitch_download_ahead_anime': ['client.download_ahead_anime'],
  'glitch_video_overlay': ['client.video_enhance'],
  'glitch_source_exit.json': ['extension_exit'],
  'glitch_back_dead_zone': ['client.reader_back_dead_zone'],
  'glitch_page_curl': ['client.reader_page_curl'],
  'glitch_skip_chapter_page': ['client.reader_skip_chapter_page'],
  'glitch_unfolded_reader_margin': ['client.reader_unfolded_margin'],
};

const _notBackedUp = <String, String>{
  'glitch_assistant_pair': 'secret in the secure storage',
  'glitch_assistant_token': 'secret in the secure storage',
  'glitch_exit_assistant_key': 'secret in the secure storage',
  'glitch_live_sync_v1': 'secret in the secure storage',
  'glitch_e2ee_fresh_v1': 'secret in the secure storage',
  'glitch_e2ee_sync': 'secret in the secure storage',
  'glitch_cookie_expiry.json': 'state of the synced cookies',
  'glitch_live_sync_traffic.json': 'counter of this device',
  'glitch_live_sync_device_name.json': 'name of this device',
  'glitch_live_sync_mode.json': 'sign-in state of this device',
  'glitch_cast_remote.json': 'input of this device',
  'glitch_downloads_paused': 'running state',
  'glitch_webview_agent': 'cache',
  'glitch_download_translate_': 'temporary folder',
  'glitch_manga_upscale_overrides': 'folder, backed up per title',
  'glitch_page_translate_overrides': 'folder, backed up per title',
  'glitch_translate': 'cache folder',
  'glitch_fonts': 'font files',
  'glitch_hls': 'cache folder',
  'glitch_models': 'model files',
  'glitch_novel_translations_v1': 'cache folder',
  'glitch_subtitle_translations_v1': 'cache folder',
  'glitch_npu': 'model files',
  'glitch_health': 'local server path',
  'glitch_settings': 'journal row',
  'glitch_settings_2': 'server capability',
  'glitch_crop_rect': 'native function',
  'glitch_decode_text': 'native function',
  'glitch_same_site': 'native function',
  'glitch_upscale': 'native function',
  'glitch_upscale_cancel': 'native function',
  'glitch_upscale_pause': 'native function',
  'glitch_upscale_set_max_pixels': 'native function',
};

const _nativePrefixes = ['glitch_mihon_', 'glitch_wireguard_'];

void main() {
  test('every glitch setting file is backed up or says why not', () {
    final name = RegExp(r"""['/](glitch_[A-Za-z0-9_]+(?:\.json)?)'""");
    final found = <String>{
      for (final file in [
        ...Directory('lib/glitch').listSync(recursive: true),
        File('lib/services/http/hls_proxy.dart'),
      ])
        if (file is File && file.path.endsWith('.dart'))
          for (final match in name.allMatches(file.readAsStringSync()))
            match[1]!,
    }..removeWhere((name) => _nativePrefixes.any(name.startsWith));
    final backedUp = glitchBackupFilesGlitch.toSet();
    expect(backedUp.intersection(_notBackedUp.keys.toSet()), isEmpty);
    expect(found.difference({...backedUp, ..._notBackedUp.keys}), isEmpty);
    expect(_notBackedUp.keys.toSet().difference(found), isEmpty);
  });

  test('every backed up setting is synced or says why not', () {
    expect(_synced.keys.toSet(), glitchBackupFilesGlitch.toSet());
    final keys = {
      for (final value in _synced.values)
        if (value is List<String>) ...value,
    };
    expect(keys, containsAll(liveSyncClientSettingsGlitch.keys));
    for (final key in keys.where((key) => key.startsWith('client.'))) {
      expect(validLiveSyncSettingGlitch(key, Object()), isFalse, reason: key);
    }
  });

  test('a setting first synced at its default does not overwrite others', () {
    const key = 'client.reader_page_curl';
    bool held(Object value, Map<String, dynamic> known) =>
        liveSyncClientSettingNewGlitch(
          key,
          value,
          known,
          liveSyncSettingGroupGlitch,
        );
    expect(held(false, {'reader_keys': {}}), isTrue);
    expect(held(true, {'reader_keys': {}}), isFalse);
    expect(held(false, {'reader_keys': {}, key: true}), isFalse);
    expect(held(false, {}), isFalse);
    expect(held(false, {'library_update': {}}), isFalse);
    for (final entry in liveSyncClientSettingsGlitch.entries) {
      expect(entry.value.valid(entry.value.fallback), isTrue);
      expect(entry.value.valid(null), isFalse);
      expect(liveSyncSettingGroupGlitch(entry.key), entry.value.group);
    }
  });
}
