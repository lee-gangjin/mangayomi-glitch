import 'dart:convert';

import 'package:collection/collection.dart';
import 'package:crypto/crypto.dart';
import 'package:mangayomi/glitch/services/extension_repositories_glitch.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';

const repoPrefixGlitch = 'client.repositories.';
const _removed = '${repoPrefixGlitch}removed';
final _page = RegExp(
  r'^client\.repositories\.(manga|anime|novel)\.([1-9][0-9]{0,3})$',
);
String _key(ItemType type) => 'browse.${type.name}ExtensionsRepo';

bool repoSettingGlitch(String key) =>
    key == _removed ||
    _page.hasMatch(key) ||
    ItemType.values.any((type) => key == _key(type));

bool validRepoSettingGlitch(String key, dynamic value) {
  if (value is! List) return false;
  if (key == _removed) {
    return value.length <= 1000 &&
        value.every(
          (id) => id is String && RegExp(r'^[a-f0-9]{32}$').hasMatch(id),
        );
  }
  bool text(dynamic v, int max) =>
      v is String &&
      utf8.encode(v).length <= max &&
      !v.contains(RegExp(r'[\x00\r\n]')) &&
      !privateRepoGlitch(v);
  return repoSettingGlitch(key) &&
      value.length <= 100 &&
      utf8.encode(jsonEncode(value)).length <=
          (key.startsWith(repoPrefixGlitch) ? 65536 : 131062) &&
      value.every((v) {
        if (v is! Map ||
            v.length != 4 ||
            v['hidden'] is! bool ||
            !text(v['name'], 512) ||
            !text(v['website'], 2048) ||
            !text(v['jsonUrl'], 2048)) {
          return false;
        }
        final uri = Uri.tryParse(v['jsonUrl'] as String);
        return uri != null &&
            const {'http', 'https'}.contains(uri.scheme) &&
            uri.host.isNotEmpty;
      });
}

String _hash(String url) =>
    sha256.convert(utf8.encode(repoKeyGlitch(url))).toString().substring(0, 32);
Set<String> _ids(Map<String, dynamic> values) => {
  for (final e in values.entries)
    if (e.key != _removed && repoSettingGlitch(e.key) && e.value is List)
      for (final row in e.value as List)
        if (row is Map && row['jsonUrl'] is String) _hash(row['jsonUrl']),
};

Map<String, dynamic> sharedReposGlitch(
  Settings settings, {
  Map<String, dynamic> before = const {},
  Map<String, dynamic> previous = const {},
}) {
  final result = <String, dynamic>{
    for (final key in before.keys)
      if (_page.hasMatch(key)) key: [],
  };
  for (final type in ItemType.values) {
    var page = <Map<String, dynamic>>[];
    var length = 2;
    var index = 0;
    result[_key(type)] = page;
    for (final repo in distinctReposGlitch(repoListGlitch(settings, type))) {
      if (privateRepositoryGlitch(repo)) continue;
      final row = {
        'name': repo.name ?? '',
        'website': repo.website ?? '',
        'jsonUrl': repo.jsonUrl!.trim(),
        'hidden': repo.hidden ?? false,
      };
      final size = utf8.encode(jsonEncode(row)).length + 1;
      if (page.length == 100 || length + size > (index == 0 ? 131062 : 65536)) {
        page = [];
        result['$repoPrefixGlitch${type.name}.${++index}'] = page;
        length = 2;
      }
      page.add(row);
      length += size;
    }
  }
  if (before.isNotEmpty) {
    final removed = {
      ...?(before[_removed] as List?)?.whereType<String>(),
      ..._ids(before),
      ..._ids(previous),
    }..removeAll(_ids(result));
    if (removed.isNotEmpty || before.containsKey(_removed)) {
      result[_removed] = removed.toList()..sort();
    }
  }
  return result;
}

Set<String> applySharedReposGlitch(
  Settings s,
  Map<String, dynamic> values, {
  bool migrate = false,
}) {
  final changed = <String>{};
  final removed = validRepoSettingGlitch(_removed, values[_removed])
      ? (values[_removed] as List).toSet()
      : const <String>{};
  for (final type in ItemType.values) {
    final key = _key(type);
    if (!validRepoSettingGlitch(key, values[key])) continue;
    final pages =
        values.keys
            .where(
              (k) =>
                  k.startsWith('$repoPrefixGlitch${type.name}.') &&
                  _page.hasMatch(k),
            )
            .toList()
          ..sort(
            (a, b) =>
                int.parse(a.split('.').last)
                    .compareTo(int.parse(b.split('.').last)),
          );
    if (pages.any((p) => !validRepoSettingGlitch(p, values[p]))) continue;
    final local = repoListGlitch(s, type);
    final stale = (values[key] as List).any(
      (row) => removed.contains(_hash(row['jsonUrl'])),
    );
    final rows = withPrivateReposGlitch([
      for (final part in [key, ...pages])
        for (final row in values[part] as List)
          if (!removed.contains(_hash(row['jsonUrl'])))
            Repo.fromJson(Map<String, dynamic>.from(row as Map)),
      for (final repo in local)
        if ((migrate || stale) &&
            !privateRepositoryGlitch(repo) &&
            !removed.contains(_hash(repo.jsonUrl ?? '')))
          repo,
    ], local);
    if (const DeepCollectionEquality().equals(
      local.map((r) => r.toJson()).toList(),
      rows.map((r) => r.toJson()).toList(),
    )) {
      continue;
    }
    setRepoListGlitch(s, type, rows);
    changed.add(key);
  }
  return changed;
}

bool filterRepositorySettingsGlitch(
  Map<String, dynamic> values, {
  required bool supportsPages,
}) {
  final blocked = values.entries.any(
    (e) =>
        repoSettingGlitch(e.key) &&
        (!validRepoSettingGlitch(e.key, e.value) ||
            (!supportsPages &&
                _page.hasMatch(e.key) &&
                (e.value as List).isNotEmpty)),
  );
  if (blocked) values.removeWhere((key, _) => repoSettingGlitch(key));
  return !blocked;
}
