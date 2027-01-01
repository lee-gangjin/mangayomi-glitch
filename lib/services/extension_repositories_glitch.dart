import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/proto/mihon_extension_store.pb.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/models/source.dart';

const repoRequestGlitch = {'useDartHttpClient': true, 'repositoryGlitch': true};

String repoKeyGlitch(String? address) {
  final raw = address?.trim() ?? '';
  final uri = Uri.tryParse(raw);
  if (uri == null || !uri.hasAuthority || !raw.contains('://')) return raw;
  final start = raw.indexOf('://') + 3;
  final end = raw.indexOf(RegExp(r'[/?#]'), start);
  var suffix = end < 0 ? '' : raw.substring(end);
  if (!uri.hasQuery &&
      !uri.hasFragment &&
      (suffix == '/' || suffix.endsWith('.json/') || suffix.endsWith('.pb/'))) {
    suffix = suffix.substring(0, suffix.length - 1);
  }
  final authority = raw.substring(start, end < 0 ? null : end);
  final prefix = authority.substring(0, authority.lastIndexOf('@') + 1);
  final port = uri.hasPort ? ':${uri.port}' : '';
  return '${uri.scheme}://$prefix${uri.host}$port$suffix';
}

bool privateRepoGlitch(String? address) {
  if (address == null || address.isEmpty) return false;
  final uri = Uri.tryParse(address);
  return uri == null ||
      uri.userInfo.isNotEmpty ||
      uri.hasQuery ||
      uri.hasFragment;
}

String repoDisplayGlitch(String address) {
  if (!privateRepoGlitch(address)) return address;
  final host = Uri.tryParse(address)?.host ?? '';
  return host.isEmpty ? '…' : '$host/…';
}

String? repoIdentityGlitch(String? address) => privateRepoGlitch(address)
    ? 'private-${sha256.convert(utf8.encode(address!))}'
    : address;

List<Repo> distinctReposGlitch(Iterable<Repo> rows) {
  final seen = <String>{};
  return [
    for (final row in rows)
      if ((row.jsonUrl ?? '').trim().isNotEmpty &&
          seen.add(repoKeyGlitch(row.jsonUrl)))
        row,
  ];
}

List<Repo> repoListGlitch(Settings s, ItemType type) =>
    switch (type) {
      ItemType.manga => s.mangaExtensionsRepo,
      ItemType.anime => s.animeExtensionsRepo,
      ItemType.novel => s.novelExtensionsRepo,
    } ??
    const [];

void setRepoListGlitch(Settings s, ItemType type, List<Repo> rows) {
  switch (type) {
    case ItemType.manga:
      s.mangaExtensionsRepo = rows;
    case ItemType.anime:
      s.animeExtensionsRepo = rows;
    case ItemType.novel:
      s.novelExtensionsRepo = rows;
  }
}

List<Repo> repositoriesGlitch(Settings s, [ItemType? preferred]) =>
    distinctReposGlitch([
      if (preferred != null) ...repoListGlitch(s, preferred),
      for (final type in ItemType.values)
        if (type != preferred) ...repoListGlitch(s, type),
    ]);

final _types = Expando<Set<ItemType>>();

Repo classifyRepoGlitch(Repo repo, Iterable<Source> sources) {
  _types[repo] = {
    for (final source in sources)
      if (source.unclassifiedGlitch) ...ItemType.values else source.itemType,
  };
  return repo;
}

Set<ItemType> repoTypesGlitch(Repo repo) =>
    _types[repo]?.isNotEmpty == true ? _types[repo]! : ItemType.values.toSet();

void editRepositoriesGlitch(Settings s, List<Repo> before, List<Repo> after) {
  final previous = {
    for (final repo in before) repoKeyGlitch(repo.jsonUrl): repo,
  };
  final next = {
    for (final repo in distinctReposGlitch(after))
      repoKeyGlitch(repo.jsonUrl): repo,
  };
  final existing = repositoriesGlitch(s)
      .map((r) => repoKeyGlitch(r.jsonUrl))
      .toSet();
  for (final type in ItemType.values) {
    final rows = <Repo>[];
    for (final row in repoListGlitch(s, type)) {
      final key = repoKeyGlitch(row.jsonUrl);
      final change = next[key];
      if (previous.containsKey(key) && change == null) continue;
      if (change != null && previous[key]?.hidden != change.hidden) {
        row.hidden = change.hidden;
      }
      rows.add(row);
    }
    for (final entry in next.entries) {
      if (!previous.containsKey(entry.key) &&
          !existing.contains(entry.key) &&
          repoTypesGlitch(entry.value).contains(type)) {
        rows.add(entry.value);
      }
    }
    setRepoListGlitch(s, type, distinctReposGlitch(rows));
  }
}

// Anime indexes can use field 8 for a flag and field 9 for sources.
List<ExtensionStoreSource> catalogSourcesGlitch(ExtensionStoreItem item) {
  if (item.sources.isNotEmpty ||
      !item.packageName.startsWith('eu.kanade.tachiyomi.animeextension.')) {
    return item.sources;
  }
  final rows = item.unknownFields.getField(9)?.lengthDelimited;
  if (rows == null) return const [];
  return rows
      .map(ExtensionStoreSource.fromBuffer)
      .where(
        (row) =>
            row.hasField(1) && row.name.isNotEmpty && row.language.isNotEmpty,
      )
      .toList();
}

bool knownMihonGlitch(String package) =>
    package.startsWith('eu.kanade.tachiyomi.extension.') ||
    package.startsWith('eu.kanade.tachiyomi.animeextension.');

Source nativeListingGlitch(Map<String, dynamic> row) {
  final type = row['itemType'];
  final unknown = type is! int || type < 0 || type >= ItemType.values.length;
  final source = Source.fromJson(unknown ? {...row, 'itemType': 0} : row)
    ..unclassifiedGlitch = unknown;
  source.isActive ??= true;
  source.lang ??= 'all';
  source.version ??= '0.0.1';
  source.id ??=
      'native-${source.sourceCodeUrl}-${source.name}-${source.lang}'.hashCode;
  return source;
}

bool offeredForGlitch(Source source, ItemType type) =>
    source.unclassifiedGlitch || source.itemType == type;

bool runnableGlitch(Source source, ItemType type) =>
    (source.unclassifiedGlitch || source.itemType == type) &&
    !(source.sourceCodeLanguage == SourceCodeLanguage.mihon &&
        type == ItemType.novel);

String repoChildGlitch(String url, String child) {
  final uri = Uri.parse(url);
  return uri
      .replace(path: '${uri.path.replaceFirst(RegExp(r'/+$'), '')}/$child')
      .toString();
}

String repoDirectoryGlitch(String url) =>
    Uri.parse(url).resolve('.').toString().replaceFirst(RegExp(r'/$'), '');

bool privateRepositoryGlitch(Repo repo) =>
    privateRepoGlitch(repo.jsonUrl) ||
    privateRepoGlitch(repo.website) ||
    privateRepoGlitch(repo.name);

void publicRepositoriesGlitch(Settings s, Map<String, dynamic> wire) {
  for (final type in ItemType.values) {
    final key = '${type.name}ExtensionsRepo';
    if (wire[key] == null) continue;
    wire[key] = [
      for (final repo in distinctReposGlitch(repoListGlitch(s, type)))
        if (!privateRepositoryGlitch(repo)) repo.toJson(),
    ];
  }
}

List<Repo> withPrivateReposGlitch(Iterable<Repo> incoming, List<Repo> local) {
  final rows = distinctReposGlitch(incoming);
  for (final (index, repo) in local.indexed) {
    if (privateRepositoryGlitch(repo)) {
      rows.insert(index.clamp(0, rows.length), repo);
    }
  }
  return distinctReposGlitch(rows);
}

void keepPrivateRepositoriesGlitch(Settings incoming, Settings local) {
  for (final type in ItemType.values) {
    final rows = repoListGlitch(local, type);
    if (!rows.any(privateRepositoryGlitch)) continue;
    setRepoListGlitch(
      incoming,
      type,
      withPrivateReposGlitch(repoListGlitch(incoming, type), rows),
    );
  }
}

List<String> repoLinksGlitch(Uri uri) {
  final urls = <String, String>{};
  for (final key in ['manga_url', 'anime_url', 'novel_url', 'url']) {
    for (final url in uri.queryParametersAll[key] ?? const <String>[]) {
      urls.putIfAbsent(repoKeyGlitch(url), () => url.trim());
    }
  }
  return urls.values.toList();
}

bool validRepoUrlGlitch(String address) {
  final uri = Uri.tryParse(address.trim());
  return uri != null &&
      uri.host.isNotEmpty &&
      const {'http', 'https'}.contains(uri.scheme);
}
