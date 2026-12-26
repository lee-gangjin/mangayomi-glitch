import 'package:mangayomi/glitch/eval/mihon/preferences_glitch.dart'; // GLITCH
import 'package:mangayomi/glitch/eval/mihon/source_glitch.dart'; // GLITCH
import 'package:mangayomi/glitch/eval/mihon/runtime_glitch.dart'; // GLITCH
import 'package:mangayomi/glitch/services/extension_catalog_glitch.dart'; // GLITCH
import 'package:mangayomi/glitch/services/extension_repositories_glitch.dart'; // GLITCH
import 'package:mangayomi/glitch/utils/version_glitch.dart'; // GLITCH
import 'package:mangayomi/glitch/repositories/source_size_glitch.dart'; // GLITCH
import 'dart:convert';

import 'package:mangayomi/eval/model/filter.dart';
import 'package:mangayomi/eval/model/source_preference.dart';
import 'package:mangayomi/repositories/source_repository.dart';
import 'package:mangayomi/eval/aidoku/service.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/services/http/m_client.dart';
import 'package:mangayomi/services/isolate_service.dart';
import 'package:mangayomi/services/extension_store_service.dart';
import 'package:mangayomi/services/extension_update.dart';
import 'package:mangayomi/utils/log/logger.dart';
import 'package:mangayomi/utils/error_toast.dart';

/// The extensions [repo] lists for [itemType] that this version of the app
/// can run.
Future<List<Source>> fetchRepoSources({
  required Repo repo,
  required ItemType itemType,
}) async {
  final http = MClient.init(reqcopyWith: repoRequestGlitch); // GLITCH
  final url = repo.jsonUrl;
  if (url == null) return [];

  if (repo.name == null ||
      repo.name!.isEmpty ||
      repo.name == '.dist' ||
      repo.name == 'dist') {
    final uri = Uri.tryParse(url);
    if (uri != null &&
        uri.host == 'raw.githubusercontent.com' &&
        uri.pathSegments.length >= 2) {
      repo.name = uri.pathSegments[1];
    }
  }

  // GLITCH

  List<Source> sourceList = [];

  // Try parsing with ExtensionStoreService (.pb, NetworkExtensionStore JSON, or legacy min.json)
  final storeResult = await readCatalogGlitch(url, http); // GLITCH
  if (storeResult != null && storeResult.sources.isNotEmpty) {
    sourceList = storeResult.sources
        .where(
          (source) =>
              offeredForGlitch(source, itemType) && // GLITCH
              (source.sourceCodeLanguage == SourceCodeLanguage.aidoku ||
                  source.sourceCodeLanguage == SourceCodeLanguage.lnreader ||
                  source.appMinVerReq == null ||
                  source.appMinVerReq!.isEmpty ||
                  compareVersions(glitchUpstreamVersion, source.appMinVerReq!) > -1), // GLITCH
        )
        .toList();
  } else {
    // Fallback parsing for non-Mihon direct JSON lists (LNReader or custom format)
    try {
      final req = await http
          .get(Uri.parse(url))
          .timeout(const Duration(seconds: 15));
      if (req.statusCode == 200) {
        final decoded = jsonDecode(utf8.decode(req.bodyBytes));
        if (decoded is List) {
          sourceList = decoded
              .expand((e) sync* {
                if (e['id'] is String &&
                    e['name'] != null &&
                    e['site'] != null &&
                    e['lang'] != null &&
                    e['version'] != null &&
                    e['url'] != null &&
                    e['iconUrl'] != null) {
                  final src = Source.fromJson(e)
                    ..apiUrl = ''
                    ..appMinVerReq = ''
                    ..dateFormat = ''
                    ..dateFormatLocale = ''
                    ..hasCloudflare = false
                    ..headers = ''
                    ..isActive = true
                    ..isAdded = false
                    ..isFullData = false
                    ..isNsfw = false
                    ..isPinned = false
                    ..lastUsed = false
                    ..sourceCode = ''
                    ..typeSource = ''
                    ..versionLast = e['version'] ?? '0.0.1'
                    ..isObsolete = false
                    ..isLocal = false
                    ..lang = _convertLang(e)
                    ..baseUrl = e['site']
                    ..sourceCodeUrl = e['url']
                    ..sourceCodeLanguage = SourceCodeLanguage.lnreader
                    ..itemType = ItemType.novel
                    ..notes = "Performance might be poor due to limited engine";
                  src.id =
                      'lnreader-plugin-"${src.name}"."${src.lang}"'.hashCode;
                  yield src;
                } else {
                  yield nativeListingGlitch(e); // GLITCH
                }
              })
              .where(
                (source) =>
                    offeredForGlitch(source, itemType) && // GLITCH
                    (source.appMinVerReq == null ||
                        source.appMinVerReq!.isEmpty ||
                        compareVersions(glitchUpstreamVersion, source.appMinVerReq!) > // GLITCH
                            -1),
              )
              .toList();
        }
      }
    } catch (e, st) {
      // A failure here drops sources from the list with no sign of why.
      AppLogger.log(
        'fetchRepoSources: filtering sources failed: ${e.runtimeType}\n$st', // GLITCH
        logLevel: LogLevel.error,
      );
    }
  }

  return sourceList.map((s) => localMihonListingGlitch(s, sourceRepository.getById)).toList(); // GLITCH
}

/// Takes in what [repo] lists: an extension seen for the first time is
/// added, and one it no longer lists is marked obsolete.
Future<void> recordRepoSources(
  List<Source> sourceList,
  Repo repo,
  ItemType itemType,
) async {
  final recorded = <Source>[]; // GLITCH
  for (final listing in sourceList) { // GLITCH
    final source = localMihonListingGlitch(listing, sourceRepository.getById); // GLITCH
    recorded.add(source); // GLITCH
    if (await newListingGlitch(source, repo)) { // GLITCH
      await _addNewSource(source, repo, source.itemType); // GLITCH
    }
  }
  await checkIfSourceIsObsolete(recorded, repo, itemType); // GLITCH
}

/// Removes the extensions offered by repositories no longer in [repos] and
/// never installed: a download button for an extension nothing offers any
/// more.
///
/// Removing a repository from its screen drops its listings, but a
/// repository removed otherwise (a restored backup, a sync, a version
/// before that) or whose address was written slightly differently left
/// them in the extensions list for good, and refreshing never took them
/// out. [offeredIds] are the extensions the repositories just read list: a
/// listing one of them still offers is kept, whatever repository it was
/// first recorded with. Installed extensions are always kept.
Future<void> removeListingsOfRemovedRepos({
  required List<Repo> repos,
  required Set<int> offeredIds,
  required ItemType itemType,
}) async {
  final orphans = (await sourceRepository.getNonLocalByItemType(itemType))
      .where(
        (s) =>
            !(s.isAdded ?? false) &&
            !offeredIds.contains(s.id) &&
            !repos.any((r) => isSameRepo(r, s.repo)),
      )
      .map((s) => s.id!)
      .toList();
  if (orphans.isNotEmpty) await sourceRepository.deleteAll(orphans);
}

/// Points extensions installed from an address [repos] no longer has at the
/// repository it moved to. Only the old address itself is believed: it names
/// its replacement ([resolveIndexUrl], by default following its index's
/// redirect), which a repository merely wearing the same name cannot do.
Future<void> followMovedRepos({
  required List<Repo> repos,
  required Map<int, List<ExtensionOffer>> offers,
  required ItemType itemType,
  Future<String?> Function(String url)? resolveIndexUrl,
}) async {
  final installed = sourceRepository.getAddedByItemType(itemType);
  final resolve = resolveIndexUrl ?? _resolveIndexUrl;
  final candidates = movedOriginCandidates(installed, repos, offers).toList();
  if (candidates.isEmpty) return;

  final resolvedList = await Future.wait([
    for (final url in candidates)
      resolve(url)
          .timeout(const Duration(seconds: 12), onTimeout: () => null)
          .catchError((_) => null),
  ]);
  for (var i = 0; i < candidates.length; i++) {
    final resolved = resolvedList[i];
    if (resolved == null) continue;
    final current = repos
        .where((r) => isSameRepo(r, Repo(jsonUrl: resolved)))
        .firstOrNull;
    if (current == null) continue;
    final url = candidates[i];
    for (final source in installed) {
      if (source.repo?.jsonUrl != url) continue;
      await sourceRepository.save(source..repo = current);
    }
  }
}

Future<String?> _resolveIndexUrl(String url) async {
  final http = MClient.init(reqcopyWith: repoRequestGlitch); // GLITCH
  return (await readCatalogGlitch(url, http))?.indexUrl; // GLITCH
}

/// Sets each installed extension's update from what the repositories offer
/// ([offers], by extension id), as [chooseUpdate] picks it, and installs it
/// straight away under [autoUpdate] when it comes from the extension's own
/// repository. One from another repository waits for the reader.
///
/// [readRepos] are the indexes that were read: an update is only taken back
/// once the repository it came from was read and no longer has it, not
/// because that repository could not be reached this time.
Future<void> applyExtensionUpdates({
  required Map<int, List<ExtensionOffer>> offers,
  required Set<String> readRepos,
  required bool autoUpdate,
  // GLITCH
  required ItemType itemType,
}) async {
  for (final installed in sourceRepository.getAddedByItemType(itemType)) {
    if (installed.isLocal ?? false) continue;
    final offer = chooseUpdate(installed, offers[installed.id] ?? const []);
    if (offer == null) {
      final from = (installed.updateRepo ?? installed.repo)?.jsonUrl;
      final pending =
          installed.updateRepo != null ||
          compareVersions(
                installed.version ?? '',
                installed.versionLast ?? '',
              ) <
              0;
      if (pending && (from == null || readRepos.contains(repoKeyGlitch(from)))) {
        await sourceRepository.save(
          installed
            ..versionLast = installed.version
            ..updateRepo = null,
        );
      }
      continue;
    }
    final foreign =
        installed.repo != null && !isSameRepo(offer.repo, installed.repo);
    if (autoUpdate && !foreign) {
      try {
        await updateSource(
          offer.listing,
          // GLITCH
          offer.repo,
          itemType,
        ).timeout(const Duration(seconds: 40));
        continue;
      } catch (e, st) {
        recordError(
          e,
          stack: st,
          source: 'extension auto update',
          detail: _describeSource(installed),
        );
        // Fall through so versionLast/updateRepo stay saved for manual retry.
      }
    }
    if (installed.versionLast == offer.listing.version &&
        isSameRepo(installed.updateRepo, offer.repo)) {
      continue;
    }
    await sourceRepository.save(
      installed
        ..versionLast = offer.listing.version
        ..updateRepo = offer.repo,
    );
  }
}

/// Updates or reinstalls the installed [installed] from the repository its
/// update was found in ([reposForUpdate]), installing exactly that
/// repository's build. Says whether anything was installed; when the
/// repository no longer has anything newer, the update is taken back.
Future<bool> installExtensionUpdate({
  required Source installed,
  required List<Repo> repos,
  // GLITCH
  required ItemType itemType,
}) async {
  final anyVersion = (installed.sourceCode ?? '').isEmpty;
  final toAsk = reposForUpdate(repos, installed, anyVersion: anyVersion);
  Object? failure;
  StackTrace? failureStack;
  for (final repo in toAsk) {
    final List<Source> listed;
    try {
      listed = await fetchRepoSources(repo: repo, itemType: itemType);
    } catch (e, st) {
      failure = e;
      failureStack = st;
      continue;
    }
    final listing = listed.where((s) => s.id == installed.id).firstOrNull;
    if (listing == null || (listing.sourceCodeUrl ?? '').isEmpty) continue;
    final newer =
        compareVersions(installed.version ?? '', listing.version ?? '') < 0;
    if (!anyVersion && !newer) continue;
    // GLITCH
    await updateSource(listing, repo, itemType);
    return true;
  }
  // Nothing reached: the update may still be there, so it stays offered and
  // the reason is told.
  if (failure != null) {
    Error.throwWithStackTrace(failure, failureStack!);
  }
  await sourceRepository.save(
    installed
      ..versionLast = installed.version
      ..updateRepo = null,
  );
  return false;
}

Future<void> updateSource(
  Source source,
  Repo? repo,
  ItemType itemType, {
  bool Function()? canInstallGlitch,
}) => installOnceGlitch(source, () async { // GLITCH
  final http = MClient.init(reqcopyWith: repoRequestGlitch); // GLITCH
  if (!runnableGlitch(source, itemType)) throw StateError('Unsupported extension type');
  source = localMihonListingGlitch(source, sourceRepository.getById); // GLITCH
  final installed = source.id == null ? null : sourceRepository.getById(source.id!);
  if (installed?.isAdded == true && installed!.itemType != itemType) {
    throw StateError('Conflicting installed extension type'); // GLITCH
  }
  source = Source.fromJson(source.toJson())..itemType = itemType;
  final req = await downloadExtensionGlitch(http, source.sourceCodeUrl!); // GLITCH
  final sourceCode =
      (source.sourceCodeLanguage == SourceCodeLanguage.mihon ||
          source.sourceCodeLanguage == SourceCodeLanguage.aidoku)
      ? base64.encode(req.bodyBytes)
      : utf8.decode(req.bodyBytes);
  if (!sourceCodeFitsGlitch(sourceCode)) throw sourceTooLargeGlitch(source); // GLITCH

  Map<String, String> headers = {};
  bool? supportLatest;
  FilterList? filterList;
  List<SourcePreference>? preferenceList;
  source.sourceCode = sourceCode;
  if (source.sourceCodeLanguage == SourceCodeLanguage.mihon) {
    headers = await fetchHeadersMihon(source, strict: true); // GLITCH
    supportLatest = await fetchSupportLatestMihon(
      source,
      strict: true, // GLITCH
    );
    filterList = await fetchFilterListMihon(source, strict: true); // GLITCH
    preferenceList = await fetchPreferencesMihon(
      source,
      strict: true, // GLITCH
    );
  } else if (source.sourceCodeLanguage == SourceCodeLanguage.aidoku) {
    final service = AidokuExtensionService(source);
    try {
      headers = service.getHeaders();
      supportLatest = service.supportsLatest;
      filterList = await service.fetchFilterList();
    } finally {
      service.dispose();
    }
  } else {
    headers = await getIsolateService.get<Map<String, String>>(
      source: source,
      serviceType: 'getHeaders',
    );
  }

  final existing = source.id != null
      ? sourceRepository.getById(source.id!)
      : null;
  restoreMihonPreferencesGlitch(existing, source, (repo ?? existing?.repo)?.jsonUrl, preferenceList); // GLITCH
  final updatedSource = Source()
    ..headers = jsonEncode(headers)
    ..supportLatest = supportLatest
    ..filterList = filterList != null ? jsonEncode(filterList.toJson()) : null
    ..preferenceList = preferenceList != null
        ? jsonEncode(preferenceList.map((e) => e.toJson()).toList())
        : null
    ..isAdded = true
    ..isPinned = existing?.isPinned ?? false
    ..lastUsed = existing?.lastUsed ?? false
    ..sourceCode = sourceCode
    ..sourceCodeUrl = source.sourceCodeUrl
    ..id = source.id
    ..apiUrl = source.apiUrl
    ..baseUrl = source.baseUrl
    ..dateFormat = source.dateFormat
    ..dateFormatLocale = source.dateFormatLocale
    ..hasCloudflare = source.hasCloudflare
    ..iconUrl = source.iconUrl
    ..unclassifiedGlitch = source.unclassifiedGlitch // GLITCH
    ..typeSource = source.typeSource
    ..lang = source.lang
    ..isNsfw = source.isNsfw
    ..name = source.name
    ..version = source.version
    ..versionLast = source.version
    ..itemType = itemType
    ..isFullData = source.isFullData ?? false
    ..appMinVerReq = source.appMinVerReq
    ..sourceCodeLanguage = source.sourceCodeLanguage
    ..additionalParams = source.additionalParams ?? ""
    ..isObsolete = false
    ..notes = source.notes
    ..repo = repo ?? existing?.repo
    ..updatedAt = DateTime.now().millisecondsSinceEpoch;

  await sourceRepository.save(updatedSource, allowedGlitch: canInstallGlitch); // GLITCH
}); // GLITCH

Future<void> _addNewSource(Source source, Repo? repo, ItemType itemType) async {
  final newSource = Source()
    ..sourceCodeUrl = source.sourceCodeUrl
    ..id = source.id
    ..sourceCode = source.sourceCode
    ..apiUrl = source.apiUrl
    ..baseUrl = source.baseUrl
    ..dateFormat = source.dateFormat
    ..dateFormatLocale = source.dateFormatLocale
    ..hasCloudflare = source.hasCloudflare
    ..iconUrl = source.iconUrl
    ..unclassifiedGlitch = source.unclassifiedGlitch // GLITCH
    ..typeSource = source.typeSource
    ..lang = source.lang
    ..isNsfw = source.isNsfw
    ..name = source.name
    ..version = source.version
    ..versionLast = source.version
    ..itemType = itemType
    ..sourceCodeLanguage = source.sourceCodeLanguage
    ..isFullData = source.isFullData ?? false
    ..appMinVerReq = source.appMinVerReq
    ..additionalParams = source.additionalParams ?? "" // GLITCH
    ..isObsolete = false
    ..notes = source.notes
    ..repo = repo
    ..updatedAt = DateTime.now().millisecondsSinceEpoch;
  await sourceRepository.save(newSource);
}

Future<void> checkIfSourceIsObsolete(
  List<Source> sourceList,
  Repo repo,
  ItemType itemType,
) async {
  if (sourceList.isEmpty) return;

  final sources = await sourceRepository.getNonLocalByItemType(itemType);

  if (sources.isEmpty) return;

  final sourceIds = sourceList
      .where((e) => e.id != null)
      .map((e) => e.id!)
      .toSet();

  if (sourceIds.isEmpty) return;

  final toUpdate = <Source>[];
  final toDelete = <int>[];
  for (var source in sources) {
    final isNowObsolete =
        !sourceIds.contains(source.id) && isSameRepo(source.repo, repo);

    if (!(source.isAdded ?? false) && isNowObsolete) {
      // Not installed and gone from the repo: nothing to install, so
      // remove the dead row instead of leaving it in the browse list.
      toDelete.add(source.id!);
      continue;
    }
    if (source.isObsolete != isNowObsolete) {
      source.isObsolete = isNowObsolete;
      source.updatedAt = DateTime.now().millisecondsSinceEpoch;
      toUpdate.add(source);
    }
  }
  if (toUpdate.isNotEmpty) {
    await sourceRepository.putAll(toUpdate);
  }
  if (toDelete.isNotEmpty) {
    await sourceRepository.deleteAll(toDelete);
  }
}

/// Compares two versions, a pre-release such as `1.0.0-beta.1` coming before
/// `1.0.0` and `-beta.2` after `-beta.1`. Build metadata (`+127`) is ignored.
int compareVersions(String version1, String version2) {
  final (core1, preRelease1) = _splitVersion(version1);
  final (core2, preRelease2) = _splitVersion(version2);

  final v1Parts = core1.split('.');
  final v2Parts = core2.split('.');
  final maxLength = v1Parts.length > v2Parts.length
      ? v1Parts.length
      : v2Parts.length;

  for (var i = 0; i < maxLength; i++) {
    final v1Value = i < v1Parts.length ? (int.tryParse(v1Parts[i]) ?? 0) : 0;
    final v2Value = i < v2Parts.length ? (int.tryParse(v2Parts[i]) ?? 0) : 0;

    final comparison = v1Value.compareTo(v2Value);
    if (comparison != 0) return comparison;
  }

  return _comparePreReleases(preRelease1, preRelease2);
}

(String, String) _splitVersion(String version) {
  final clean = version
      .trim()
      .replaceFirst(RegExp(r'^[vV]'), '')
      .split('+')
      .first;
  final dash = clean.indexOf('-');
  if (dash == -1) return (clean, '');
  return (clean.substring(0, dash), clean.substring(dash + 1).toLowerCase());
}

int _comparePreReleases(String preRelease1, String preRelease2) {
  if (preRelease1 == preRelease2) return 0;
  // The final version comes after all of its pre-releases.
  if (preRelease1.isEmpty) return 1;
  if (preRelease2.isEmpty) return -1;

  final v1Parts = preRelease1.split('.');
  final v2Parts = preRelease2.split('.');
  final minLength = v1Parts.length < v2Parts.length
      ? v1Parts.length
      : v2Parts.length;

  for (var i = 0; i < minLength; i++) {
    final v1Value = int.tryParse(v1Parts[i]);
    final v2Value = int.tryParse(v2Parts[i]);

    final int comparison;
    if (v1Value != null && v2Value != null) {
      comparison = v1Value.compareTo(v2Value);
    } else if (v1Value != null) {
      comparison = -1;
    } else if (v2Value != null) {
      comparison = 1;
    } else {
      comparison = v1Parts[i].compareTo(v2Parts[i]).sign;
    }
    if (comparison != 0) return comparison;
  }

  return v1Parts.length.compareTo(v2Parts.length);
}

Future<Map<String, String>> fetchHeadersMihon(
  Source source, {
  bool strict = false, // GLITCH
}) async {
  try {
    final name = source.itemType == ItemType.anime ? "Anime" : "Manga";
    final data = await mihonMetadataGlitch<List>(source, 'headers$name'); // GLITCH
    final Map<String, String> headers = {};
    for (var i = 0; i + 1 < data.length; i += 2) {
      headers[data[i].toString()] = data[i + 1].toString();
    }
    return headers;
  } catch (error, stackTrace) {
    if (strict) rethrow; // GLITCH
    recordError(
      error,
      stack: stackTrace,
      source: 'fetch_sources_list',
      detail: _describeSource(source),
    );
    return {};
  }
}

Future<bool> fetchSupportLatestMihon(
  Source source, {
  bool strict = false, // GLITCH
}) async {
  try {
    final name = source.itemType == ItemType.anime ? "Anime" : "Manga";
    final data = await mihonMetadataGlitch<bool>(source, 'supportLatest$name'); // GLITCH
    return data;
  } catch (error, stackTrace) {
    if (strict) rethrow; // GLITCH
    recordError(
      error,
      stack: stackTrace,
      source: 'fetch_sources_list',
      detail: _describeSource(source),
    );
    return false;
  }
}

Future<FilterList?> fetchFilterListMihon(
  Source source, {
  bool strict = false, // GLITCH
}) async {
  try {
    final name = source.itemType == ItemType.anime ? "Anime" : "Manga";
    final data = await mihonMetadataGlitch<List>(source, 'filters$name'); // GLITCH
    return FilterList(filtersFromJson(data));
  } catch (error, stackTrace) {
    if (strict) rethrow; // GLITCH
    recordError(
      error,
      stack: stackTrace,
      source: 'fetch_sources_list',
      detail: _describeSource(source),
    );
    return null;
  }
}

String _describeSource(Source source) =>
    'Source: ${source.name} (${source.lang}, ${source.sourceCodeLanguage.name})';

SelectFilterOption? _selectOption(dynamic e) {
  final value = e is Map ? e['value'] : e;
  if (value == null) return null;
  return SelectFilterOption('$value', '$value', null);
}

List<dynamic> filtersFromJson(List<dynamic> json) {
  return json.expand((e) sync* {
    if (e is! Map) return;
    if (e['name'] is String &&
        e['state'] is Map<String, dynamic> &&
        e['values'] is List) {
      yield SortFilter(
        "${e['name']}Filter",
        e['name'],
        SortState(
          e['state']['index'] is int ? e['state']['index'] : 0,
          e['state']['ascending'] == true,
          null,
        ),
        (e['values'] as List)
            .map(_selectOption)
            .whereType<SelectFilterOption>()
            .toList(),
        null,
      );
    } else if (e['name'] is String &&
        e['state'] is int &&
        (e['values'] is List || e['vals'] is List)) {
      yield SelectFilter(
        "${e['name']}Filter",
        e['name'],
        e['state'],
        e['vals'] is List
            ? (e['vals'] as List)
                  .map(
                    (e) => e is Map && e['first'] != null
                        ? SelectFilterOption(
                            '${e['first']}',
                            '${e['second'] ?? e['first']}',
                            null,
                          )
                        : null,
                  )
                  .whereType<SelectFilterOption>()
                  .toList()
            : e['values'] is List
            ? (e['values'] as List)
                  .map(_selectOption)
                  .whereType<SelectFilterOption>()
                  .toList()
            : [],
        "SelectFilter",
      );
    } else if (e['name'] is String && e['state'] is bool) {
      yield CheckBoxFilter(
        null,
        e['name'],
        e['id'] ?? e['name'],
        null,
        state: e['state'],
      );
    } else if (e['name'] is String &&
        e['included'] is bool &&
        e['ignored'] is bool &&
        e['excluded'] is bool) {
      yield TriStateFilter(
        null,
        e['name'],
        e['id'] ?? e['name'],
        null,
        state: e['state'] is int ? e['state'] : 0,
      );
    } else if (e['name'] is String && e['state'] is List) {
      yield GroupFilter(
        "${e['name']}Filter",
        e['name'],
        filtersFromJson((e['state'] as List)),
        "GroupFilter",
      );
    } else if (e['name'] is String && e['state'] is String) {
      yield TextFilter(
        "${e['name']}Filter",
        e['name'],
        null,
        state: e['state'],
      );
    } else if (e['name'] is String && e['state'] is int) {
      yield HeaderFilter(e['name'], "${e['name']}Filter");
    }
  }).toList();
}

Future<List<SourcePreference>?> fetchPreferencesMihon(
  Source source, {
  bool strict = false, // GLITCH
}) async {
  try {
    final name = source.itemType == ItemType.anime ? "Anime" : "Manga";
    final data = await mihonMetadataGlitch<List>(source, 'preferences$name'); // GLITCH
    return data
        .whereType<Map<String, dynamic>>()
        .map(
          (e) => SourcePreference.fromJson(e)
            ..id = null
            ..sourceId = source.id,
        )
        .toList();
  } catch (error, stackTrace) {
    if (strict) rethrow; // GLITCH
    recordError(
      error,
      stack: stackTrace,
      source: 'fetch_sources_list',
      detail: _describeSource(source),
    );
    return null;
  }
}

String _convertLang(dynamic e) {
  return ExtensionStoreService.convertLnreaderLang(e);
}
