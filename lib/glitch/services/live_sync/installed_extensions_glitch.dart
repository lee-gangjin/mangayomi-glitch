import 'dart:convert';

import 'package:collection/collection.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/glitch/eval/mihon/source_glitch.dart';
import 'package:mangayomi/glitch/repositories/live_sync_journal_glitch.dart';
import 'package:mangayomi/glitch/services/extension_repositories_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/extension_preferences_glitch.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/services/fetch_sources_list.dart';
import 'package:mangayomi/utils/log/logger.dart';

const pendingExtensionsGlitch = 'pending_extensions';

Map<String, String> pendingInstallsGlitch(LiveSyncJournalGlitch j) {
  final row = j.getSync('control', pendingExtensionsGlitch);
  return row == null ? {} : Map<String, String>.from(jsonDecode(row.data));
}

Map<String, String> installedExtensionsGlitch(Isar db) {
  final result = <String, String>{};
  for (final s in db.sources.where().isAddedEqualTo(true).findAllSync()) {
    if (s.isLocal == true ||
        s.id == null ||
        (s.repo?.jsonUrl ?? '').isEmpty ||
        privateRepositoryGlitch(s.repo!)) {
      continue;
    }
    final key = extensionPreferenceSourceGlitch(s);
    if (_parse(key) == null) continue;
    final version = s.version ?? '';
    result[key] = _validVersion(version) ? version : '';
  }
  return result;
}

Map<String, String> extensionSnapshotGlitch(LiveSyncJournalGlitch j) {
  final result = installedExtensionsGlitch(j.db);
  for (final e in pendingInstallsGlitch(j).entries) {
    final local = result[e.key];
    if (local == null || compareVersions(local, e.value) < 0) {
      result[e.key] = e.value;
    }
  }
  return result;
}

typedef _IdentityGlitch = ({
  String language,
  String repo,
  int id,
  String lang,
  ItemType type,
});

_IdentityGlitch? _parse(dynamic value) {
  if (value is! String || utf8.encode(value).length > 4096) return null;
  try {
    final parts = jsonDecode(value);
    if (parts is! List || parts.length != 5 || parts.any((p) => p is! String)) {
      return null;
    }
    final id = int.tryParse(parts[2] as String);
    final type = ItemType.values.firstWhereOrNull((t) => t.name == parts[4]);
    if (id == null || type == null || privateRepoGlitch(parts[1] as String)) {
      return null;
    }
    return (
      language: parts[0] as String,
      repo: repoKeyGlitch(parts[1] as String),
      id: id,
      lang: parts[3] as String,
      type: type,
    );
  } catch (_) {
    return null;
  }
}

bool validLiveSyncInstalledExtensionsGlitch(dynamic value) =>
    value is List &&
    value.length <= 1000 &&
    value.every((v) => _parse(v) != null);

final _versionGlitch = RegExp(r'^\d+(\.\d+){0,3}$');

bool _validVersion(String v) => v.length <= 32 && _versionGlitch.hasMatch(v);

bool validLiveSyncExtensionVersionsGlitch(dynamic value) =>
    value is Map &&
    value.length <= 1000 &&
    value.entries.every(
      (e) =>
          _parse(e.key) != null &&
          e.value is String &&
          _validVersion(e.value as String),
    );

void stageExtensionInstallsGlitch(
  LiveSyncJournalGlitch j,
  List<String>? wanted,
  Map<String, String>? versions,
) {
  final previous = pendingInstallsGlitch(j);
  final installed = {
    for (final e in installedExtensionsGlitch(j.db).entries)
      _parse(e.key): e.value,
  };
  final pending = <String, String>{};
  final keys = wanted ?? {...previous.keys, ...?versions?.keys};
  for (final key in keys) {
    final mine = installed[_parse(key)];
    if (wanted == null && mine == null && !previous.containsKey(key)) continue;
    final target = versions?[key] ?? previous[key] ?? '';
    if (mine == null ||
        (target.isNotEmpty &&
            mine.isNotEmpty &&
            compareVersions(mine, target) < 0)) {
      pending[key] = target;
    }
  }
  if (const MapEquality<String, String>().equals(previous, pending)) return;
  if (pending.isEmpty) {
    j.records.deleteSync(j.getSync('control', pendingExtensionsGlitch)!.id);
  } else {
    j.records.putSync(j.row('control', pendingExtensionsGlitch, pending));
  }
}

Future<void> installLiveSyncExtensionsGlitch(
  Isar db,
  Iterable<String> wanted,
  bool Function() active,
) async {
  final groups = <(String, ItemType), Set<_IdentityGlitch>>{};
  for (final identity in wanted) {
    final parsed = _parse(identity);
    if (parsed != null) {
      (groups[(parsed.repo, parsed.type)] ??= {}).add(parsed);
    }
  }
  for (final entry in groups.entries) {
    if (!active()) return;
    final (url, type) = entry.key;
    Repo? registered() =>
        repositoriesGlitch(
          db.settings.getSync(227) ?? Settings(),
          type,
        ).firstWhereOrNull(
          (r) => !privateRepositoryGlitch(r) && repoKeyGlitch(r.jsonUrl) == url,
        );
    final repo = registered();
    if (repo == null) continue;
    final List<Source> listed;
    try {
      listed = await fetchRepoSources(repo: repo, itemType: type);
    } catch (e) {
      AppLogger.log(
        'LiveSync extensions: repository unavailable',
        logLevel: LogLevel.warning,
      );
      continue;
    }
    for (final want in entry.value) {
      if (!active()) return;
      final source = listed
          .where(
            (s) =>
                catalogIdGlitch(s) == want.id &&
                (s.lang ?? '') == want.lang &&
                s.sourceCodeLanguage.name == want.language &&
                runnableGlitch(s, type),
          )
          .singleOrNull;
      if (source == null || (source.sourceCodeUrl ?? '').isEmpty) continue;
      bool allowed() {
        if (!active() || registered() == null) return false;
        final existing = db.sources.getSync(source.id!);
        if (existing == null) return true;
        if (existing.isLocal == true) return false;
        if (existing.isAdded != true) {
          return existing.repo == null ||
              repoKeyGlitch(existing.repo?.jsonUrl) == want.repo;
        }
        return _parse(extensionPreferenceSourceGlitch(existing)) == want &&
            (mihonIdGlitch(existing) == null ||
                mihonIdGlitch(existing) == mihonIdGlitch(source)) &&
            compareVersions(existing.version ?? '', source.version ?? '') < 0;
      }

      if (!allowed()) continue;
      try {
        await updateSource(source, repo, type, canInstallGlitch: allowed);
      } catch (e) {
        AppLogger.log(
          'LiveSync extensions: installation failed',
          logLevel: LogLevel.warning,
        );
      }
    }
  }
}
