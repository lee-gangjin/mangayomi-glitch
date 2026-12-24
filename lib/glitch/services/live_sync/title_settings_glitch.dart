import 'package:mangayomi/glitch/services/extension_repositories_glitch.dart';
import 'package:mangayomi/glitch/repositories/title_settings_files_glitch.dart'
    show wipeTitleSettingsGlitch, mangaUpscaleOverridesDirGlitch;
export 'package:mangayomi/glitch/repositories/title_settings_files_glitch.dart'
    show wipeTitleSettingsGlitch;

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/glitch/eval/mihon/source_glitch.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/glitch/repositories/live_sync_journal_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/codec_glitch.dart';
import 'package:mangayomi/glitch/services/translate/page_translate_glitch.dart';
import 'package:mangayomi/glitch/services/upscale/upscale_glitch.dart';
import 'package:path_provider/path_provider.dart';

const titleSettingGroupsGlitch = {
  'title_ocr',
  'title_upscale',
  'client.title_translate',
};
String titleSettingKeyGlitch(String group, String source, String url) =>
    '$group.${sha256.convert(utf8.encode('$source\n$url'))}';

bool validTitleSettingGlitch(String key, dynamic wire) {
  bool text(dynamic v) =>
      v is String &&
      v.isNotEmpty &&
      utf8.encode(v).length <= 4096 &&
      !v.contains(RegExp(r'[\x00\r\n]'));
  final group = key.startsWith('client.title_translate.')
      ? 'client.title_translate'
      : key.split('.').first;
  if (!titleSettingGroupsGlitch.contains(group) ||
      wire is! Map ||
      wire.length != 3 ||
      !text(wire['source_key']) ||
      !text(wire['url']) ||
      !wire.containsKey('value') ||
      key != titleSettingKeyGlitch(group, wire['source_key'], wire['url'])) {
    return false;
  }
  final value = wire['value'];
  if (value == null) return true;
  if (group == 'title_upscale') {
    return MangaUpscaleModeGlitch.values.any((mode) => mode.name == value);
  }
  if (group == 'client.title_translate') {
    return value is Map &&
        value.length == 4 &&
        PageTranslateSettingGlitch.ocrs.contains(value['ocr']) &&
        PageTranslateSettingGlitch.translators.contains(value['translator']) &&
        value['compatible'] is bool &&
        value['consistencySummary'] is bool;
  }
  return value is Map &&
      value.length == 4 &&
      value['enabled'] is bool &&
      value['assistant'] is bool &&
      value.containsKey('source') &&
      value.containsKey('target') &&
      (value['source'] == null ||
          PageTranslateSettingGlitch.sources.contains(value['source'])) &&
      (value['target'] == null ||
          PageTranslateSettingGlitch.targets.contains(value['target']));
}

Map<int, List<Map<String, dynamic>>> titleSettingIdentitiesGlitch(
  LiveSyncJournalGlitch journal, [
  List<int>? ids,
]) {
  final result = <int, List<Map<String, dynamic>>>{};
  final sources = <int, Source?>{};
  for (final manga
      in ids == null
          ? journal.db.mangas.where().findAllSync()
          : journal.db.mangas.getAllSync(ids).nonNulls) {
    final id = manga.id;
    if (id == null) continue;
    final source = manga.sourceId == null
        ? null
        : sources.putIfAbsent(
            manga.sourceId!,
            () => journal.db.sources.getSync(manga.sourceId!),
          );
    if (source == null || manga.link == null || manga.link!.isEmpty) continue;
    try {
      final local = <String, dynamic>{
        'kind': 'work',
        'source_key': jsonEncode([
          source.sourceCodeLanguage.name,
          repoIdentityGlitch(source.repo?.jsonUrl) ?? 'builtin',
          '${catalogIdGlitch(source)}',
          source.lang ?? manga.lang ?? '',
        ]),
        'url': normalizeLiveSyncURLGlitch(
          manga.link!,
          lenient: journal.lenientIdentities,
        ),
      };
      if (LiveSyncCodecGlitch(journal)
          .mediaTaken('work/$id', manga.itemType.index, () => local)) {
        continue;
      }
      final saved = journal.getSync('remote', 'work/$id');
      final state = saved == null
          ? <String, dynamic>{}
          : liveSyncMapGlitch(jsonDecode(saved.data));
      result[id] =
          [
                if (state['entity'] is Map) liveSyncMapGlitch(state['entity']),
                local,
                for (final alias in state['aliases'] as List? ?? [])
                  liveSyncMapGlitch(alias),
              ]
              .where(
                (identity) =>
                    identity['kind'] == 'work' &&
                    identity['source_key'] is String &&
                    identity['url'] is String,
              )
              .toList();
    } on Exception catch (_) {}
  }
  return result;
}

Future<Map<String, dynamic>> readTitleSettingsGlitch(
  LiveSyncJournalGlitch journal, {
  Set<String> groups = titleSettingGroupsGlitch,
}) async {
  final selected = {'title_ocr', 'title_upscale'}.intersection(groups);
  if (selected.isEmpty) return {};
  final root = await getApplicationSupportDirectory();
  final result = <String, dynamic>{};
  for (final group in selected) {
    final dir = Directory(
      '${root.path}/${group == 'title_ocr' ? pageTranslateOverridesDirGlitch : mangaUpscaleOverridesDirGlitch}',
    );
    if (!await dir.exists()) continue;
    await for (final file in dir.list()) {
      if (file is! File) continue;
      final id = int.tryParse(file.uri.pathSegments.last);
      final identity = id == null
          ? null
          : titleSettingIdentitiesGlitch(journal, [id])[id]?.firstOrNull;
      if (identity == null || await file.length() > 65536) continue;
      final content = await file.readAsString();
      dynamic value;
      try {
        value = group == 'title_upscale'
            ? (content == 'default' ? null : content)
            : jsonDecode(content);
      } on FormatException {
        continue;
      }
      void put(String kind, dynamic value) {
        final key = titleSettingKeyGlitch(
          kind,
          identity['source_key'],
          identity['url'],
        );
        final wire = {
          'source_key': identity['source_key'],
          'url': identity['url'],
          'value': value,
        };
        if (validTitleSettingGlitch(key, wire)) result[key] = wire;
      }

      if (group == 'title_ocr') {
        if (value == null) {
          put('client.title_translate', null);
        } else if (value is Map) {
          final setting = PageTranslateSettingGlitch.fromJson(
            Map<String, dynamic>.from(value),
          );
          value = setting.toJson();
          put('client.title_translate', {
            'ocr': setting.ocr,
            'translator': setting.translator,
            'compatible': setting.compatible,
            'consistencySummary': setting.consistencySummary,
          });
        }
      }
      put(group, value);
    }
  }
  return result;
}

Future<void> applyTitleSettingsGlitch(
  Ref ref,
  LiveSyncJournalGlitch journal,
  Map<String, dynamic> values,
) async {
  if (values.isEmpty) return;
  final ids = <String, int>{};
  for (final entry in titleSettingIdentitiesGlitch(journal).entries) {
    for (final identity in entry.value) {
      for (final group in titleSettingGroupsGlitch) {
        ids[titleSettingKeyGlitch(
              group,
              identity['source_key'],
              identity['url'],
            )] =
            entry.key;
      }
    }
  }
  final entries = values.entries.toList()
    ..sort(
      (a, b) => (a.key.startsWith('client.') ? 1 : 0).compareTo(
        b.key.startsWith('client.') ? 1 : 0,
      ),
    );
  for (final entry in entries) {
    final id = ids[entry.key];
    if (id == null || !validTitleSettingGlitch(entry.key, entry.value)) {
      continue;
    }
    final value = entry.value['value'];
    if (entry.key.startsWith('title_upscale.')) {
      final provider = mangaUpscaleOverrideProviderGlitch(id);
      final incoming = MangaUpscaleModeGlitch.values
          .where((mode) => mode.name == value)
          .firstOrNull;
      if (await ref.read(provider.future) != incoming) {
        await ref.read(provider.notifier).set(incoming);
      }
      continue;
    }
    final provider = pageTranslateOverrideProviderGlitch(id);
    final current = await ref.read(provider.future);
    PageTranslateSettingGlitch? incoming;
    if (entry.key.startsWith('client.title_translate.')) {
      if (current == null || value == null) continue;
      incoming = PageTranslateSettingGlitch.fromJson({
        ...current.toFileJson(),
        ...Map<String, dynamic>.from(value),
      });
    } else {
      incoming = value == null
          ? null
          : PageTranslateSettingGlitch.fromJson(
              Map<String, dynamic>.from(value),
            ).mergeLocalGlitch(current ?? const PageTranslateSettingGlitch());
    }
    if (jsonEncode(current?.toFileJson()) !=
        jsonEncode(incoming?.toFileJson())) {
      await ref.read(provider.notifier).set(incoming);
    }
  }
}

Future<int> cleanTitleSettingsGlitch(Set<int> liveIds) async {
  final root = await getApplicationSupportDirectory();
  final orphans = <int>{};
  for (final name in [
    pageTranslateOverridesDirGlitch,
    'glitch_manga_upscale_overrides',
  ]) {
    final dir = Directory('${root.path}/$name');
    if (!await dir.exists()) continue;
    await for (final file in dir.list()) {
      final id = int.tryParse(file.uri.pathSegments.last);
      if (id != null && !liveIds.contains(id)) orphans.add(id);
    }
  }
  for (final id in orphans) {
    await wipeTitleSettingsGlitch(id);
  }
  return orphans.length;
}
