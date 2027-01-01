import 'dart:convert';

import 'package:mangayomi/services/live_sync/app_settings_glitch.dart';
import 'package:mangayomi/services/live_sync/account_glitch.dart';
import 'package:mangayomi/services/live_sync/codec_glitch.dart';
import 'package:mangayomi/repositories/live_sync_journal_glitch.dart';

Future<Map<String, dynamic>> fetchLiveSyncSettingsGlitch(
  Future<Map<String, dynamic>> Function(Map<String, dynamic>) request, {
  bool settingsOnly = false,
  Future<bool> Function()? refreshSettingsOnly,
}) async {
  final id = liveSyncIDGlitch();
  var page = '';
  final seen = <String>{};
  do {
    Map<String, dynamic> response;
    try {
      response = await request({
        if (!settingsOnly) 'id': id,
        if (page.isNotEmpty) 'page': page,
        if (settingsOnly && page.isEmpty) 'kinds': ['settings'],
      });
    } on LiveSyncErrorGlitch catch (error) {
      if (!settingsOnly ||
          !const {'invalid_request', 'invalid_page'}.contains(error.code) ||
          refreshSettingsOnly == null ||
          await refreshSettingsOnly()) {
        rethrow;
      }
      return fetchLiveSyncSettingsGlitch(request);
    }
    if (response['items'] is! List || response['next_page'] is! String) {
      throw const LiveSyncErrorGlitch('invalid_response');
    }
    if (settingsOnly &&
        (response['cursor'] != '' ||
            (response['items'] as List).any(
              (item) =>
                  liveSyncMapGlitch(
                    liveSyncMapGlitch(item)['entity'],
                  )['kind'] !=
                  'settings',
            ))) {
      if (refreshSettingsOnly == null || await refreshSettingsOnly()) {
        throw const LiveSyncErrorGlitch('invalid_response');
      }
      return fetchLiveSyncSettingsGlitch(request);
    }
    for (final item in response['items'] as List) {
      final state = liveSyncMapGlitch(item);
      final entity = liveSyncMapGlitch(state['entity']);
      if (entity['kind'] == 'settings' && entity['url'] == 'glitch') {
        return state;
      }
    }
    page = response['next_page'] as String;
    if (page.isNotEmpty && !seen.add(page)) {
      throw const LiveSyncErrorGlitch('invalid_response');
    }
  } while (page.isNotEmpty);
  return {};
}

void prepareLiveSyncSettingStartGlitch(
  LiveSyncJournalGlitch journal,
  String group,
) {
  final row = journal.getSync('local', 'settings/glitch');
  if (row == null) return;
  final data = liveSyncMapGlitch(jsonDecode(row.data));
  Map<String, dynamic> withoutGroup(dynamic value) =>
      liveSyncMapGlitch(value)
        ..removeWhere((key, _) => liveSyncSettingGroupGlitch(key) == group);
  data['value'] = withoutGroup(data['value']);
  final tail = data['tail'];
  final pending = tail is String ? journal.getSync('outbox', tail) : null;
  if (pending != null && !pending.sealed) {
    final intent = liveSyncMapGlitch(jsonDecode(pending.data));
    if (intent['before'] != null) {
      intent['before'] = withoutGroup(intent['before']);
    }
    pending.data = jsonEncode(intent);
    journal.records.putSync(pending);
  }
  row.data = jsonEncode(data);
  journal.records.putSync(row);
}
