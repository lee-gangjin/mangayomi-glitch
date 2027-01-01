import 'package:mangayomi/services/live_sync/local_settings_glitch.dart';

import 'dart:convert';
import 'dart:io';

import 'package:mangayomi/utils/atomic_json.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/repositories/db_write_queue.dart';
import 'package:path_provider/path_provider.dart';
import 'package:mangayomi/services/live_sync/app_settings_glitch.dart';
import 'package:mangayomi/utils/error_toast.dart';

const liveSyncOptInKeysGlitch = {'extension_cookies'};

const liveSyncSelectionParentsGlitch = {
  'network_settings': 'general_settings',
  'library_schedule': 'general_settings',
  'navigation_settings': 'appearance_settings',
  'navigation_badge': 'library_settings',
  'ai_models': 'ai_api',
  'tracking_settings': 'general_settings',
  'security_settings': 'general_settings',
  'storage_settings': 'general_settings',
  'update_settings': 'general_settings',
};

final liveSyncSettingKeysGlitch = {
  'sni_fragmentation',
  'ignore_certificate_errors',
  'library_update',
  'reader_keys',
  'page_translate',
  'title_ocr',
  'title_upscale',
  'hide_recommendations_and_related',
  'client.hide_chapter_number_notice',
  'client.library_update_hide_toast',
  'client.library_update_refresh_on_open',
  'ai_api',
  'assistant',
  ...liveSyncOptInKeysGlitch,
  for (final key in liveSyncSettingGroupsGlitch)
    if (!liveSyncLocalSettingGroupsGlitch.contains(key)) key,
};

const liveSyncListFormatKeysGlitch = {
  'sni_fragmentation',
  'ignore_certificate_errors',
  'library_update',
  'reader_keys',
  'hide_recommendations_and_related',
  'appearance_settings',
  'reader_settings',
  'novel_reader_settings',
  'player_settings',
  'library_settings',
  'download_settings',
  'video_enhance',
  'novel_defaults',
  'installed_extensions',
  'extension_preferences',
  'general_settings',
  'browse_settings',
};

final liveSyncSettingsFileProviderGlitch = Provider<Future<File>>(
  (ref) async => File(
    '${(await getApplicationSupportDirectory()).path}/glitch_live_sync_settings.json',
  ),
);

final liveSyncSettingsProviderGlitch =
    AsyncNotifierProvider<LiveSyncSettingsControllerGlitch, Set<String>>(
      LiveSyncSettingsControllerGlitch.new,
      retry: (_, _) => null,
    );

class LiveSyncSettingsControllerGlitch extends AsyncNotifier<Set<String>> {
  bool legacySelection = false;
  @override
  Future<Set<String>> build() async {
    legacySelection = false;
    final file = await ref.watch(liveSyncSettingsFileProviderGlitch);
    if (!await file.exists()) {
      return liveSyncSettingKeysGlitch.difference(liveSyncOptInKeysGlitch);
    }
    Object? json;
    try {
      json = jsonDecode(await file.readAsString());
    } catch (e, st) {
      recordError(e, stack: st, source: 'live_sync settings selection');
      return {};
    }
    final enabled = json is List ? json : null;
    final list = enabled ?? (json is Map ? json['disabled'] : null);
    if (list is! List) {
      recordError(
        'Invalid settings selection',
        source: 'live_sync settings selection',
      );
      return {};
    }
    final keys = list
        .whereType<String>()
        .where(liveSyncSettingKeysGlitch.contains)
        .toSet();
    final chosen = json is Map ? json['enabled'] : null;
    final selected = liveSyncSettingKeysGlitch.difference({
      ...enabled != null ? liveSyncListFormatKeysGlitch.difference(keys) : keys,
      for (final key in liveSyncOptInKeysGlitch)
        if (chosen is! List || !chosen.contains(key)) key,
    });
    legacySelection = json is! Map || json['version'] != 2;
    if (legacySelection) {
      for (final entry in liveSyncSelectionParentsGlitch.entries) {
        if (!selected.contains(entry.value)) selected.remove(entry.key);
      }
    }
    return selected;
  }

  final _writes = DbWriteQueue();
  Future<void> select(String key, bool enabled) {
    if (!liveSyncSettingKeysGlitch.contains(key)) {
      throw ArgumentError.value(key);
    }
    final result = _writes.run(() async {
      final selected = {...(state.value ?? await future)};
      enabled ? selected.add(key) : selected.remove(key);
      final file = await ref.read(liveSyncSettingsFileProviderGlitch);
      final chosen = selected.intersection(liveSyncOptInKeysGlitch);
      await writeJsonFileGlitch(file, {
        'version': 2,
        'disabled': liveSyncSettingKeysGlitch.difference({
          ...selected,
          ...liveSyncOptInKeysGlitch,
        }).toList()..sort(),
        if (chosen.isNotEmpty) 'enabled': chosen.toList(),
      });
      legacySelection = false;
      if (ref.mounted) state = AsyncData(selected);
    });
    return result;
  }
}
