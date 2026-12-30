import 'package:mangayomi/glitch/services/live_sync/repositories_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/app_settings_glitch.dart';

const liveSyncLocalSettingGroupsGlitch = {
  'manga_upscale',
  'extension_upscale',
  'upscale_options',
  'download_upscale',
  'remote_upscale',
};

bool liveSyncLocalSettingGlitch(String key) =>
    liveSyncLocalSettingGroupsGlitch.contains(key.split('.').first) ||
    const {
      'general.enableDiscordRpc',
      'general.hideDiscordRpcInIncognito',
      'general.rpcShowReadingWatchingProgress',
      'general.rpcShowTitle',
      'general.rpcShowCoverImage',
    }.contains(key);

bool liveSyncLocalMutationGlitch(Map mutation, Map entity) {
  final field = mutation['field'];
  if (entity['kind'] != 'settings' ||
      entity['url'] != 'glitch' ||
      field is! String ||
      !field.startsWith('preference.')) {
    return false;
  }
  final key = field.substring('preference.'.length);
  if (liveSyncLocalSettingGlitch(key) || key == 'video_enhance') return true;
  if (mutation['operation'] != 'set' ||
      !(repoSettingGlitch(key) ||
          key == 'installed_extensions' ||
          key == 'installed_extension_versions' ||
          key.startsWith('extension.'))) {
    return false;
  }
  final value = mutation['value'];
  return value is! Map || !validLiveSyncSettingGlitch(key, value['value']);
}

Map<String, dynamic>? liveSyncVideoEnhanceGlitch(Map<String, dynamic> fields) {
  Map<String, dynamic>? result;
  var revision = BigInt.from(-1);
  for (final key in ['video_enhance', 'client.video_enhance']) {
    final field = fields['preference.$key'];
    if (field is! Map || field['value'] is! Map) continue;
    final value = field['value']['value'];
    final next = BigInt.tryParse('${field['revision']}');
    if (value is! Map || value['overlay'] is! bool || next == null) continue;
    if (next >= revision) {
      result = {'overlay': value['overlay']};
      revision = next;
    }
  }
  return result;
}
