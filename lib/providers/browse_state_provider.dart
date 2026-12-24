import 'package:mangayomi/glitch/services/extension_repositories_glitch.dart'; // GLITCH
import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http_interceptor/http_interceptor.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:mangayomi/services/fetch_item_sources.dart';
import 'package:mangayomi/services/http/m_client.dart';
import 'package:mangayomi/services/extension_store_service.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:mangayomi/utils/error_toast.dart';
part 'browse_state_provider.g.dart';

// GLITCH
final developerModeStateProvider = NotifierProvider<DeveloperModeState, bool>(
  DeveloperModeState.new,
);

class DeveloperModeState extends Notifier<bool> {
  @override
  bool build() {
    return settingsRepository.currentOrNull?.developerMode ?? false;
  }

  void set(bool value) {
    state = value;
    settingsRepository.update((s) => s.developerMode = value);
  }
}

@riverpod
class OnlyIncludePinnedSourceState extends _$OnlyIncludePinnedSourceState {
  @override
  bool build() {
    return settingsRepository.current.onlyIncludePinnedSources!;
  }

  void set(bool value) {
    state = value;
    settingsRepository.update((s) => s.onlyIncludePinnedSources = value);
  }
}

@riverpod
class ShowNSFWState extends _$ShowNSFWState {
  @override
  bool build() {
    return settingsRepository.current.showNSFW ?? false;
  }

  void set(bool value) {
    state = value;
    settingsRepository.update((s) => s.showNSFW = value);
  }
}

@riverpod
class ShowNavDoubleTapTooltipState extends _$ShowNavDoubleTapTooltipState {
  @override
  bool build() {
    return settingsRepository.current.showNavDoubleTapTooltip ?? true;
  }

  void set(bool value) {
    state = value;
    settingsRepository.update((s) => s.showNavDoubleTapTooltip = value);
  }
}

@riverpod
class ExtensionsRepoState extends _$ExtensionsRepoState {
  // GLITCH
  @override
  List<Repo> build(ItemType itemType) =>
      repositoriesGlitch(settingsRepository.current, itemType);

  bool containsRepo(String url) =>
      state.any((r) => repoKeyGlitch(r.jsonUrl) == repoKeyGlitch(url));

  void setVisibility(Repo repo, bool hidden) {
    final value = state.map((e) {
      if (e == repo) {
        return Repo(
          name: e.name,
          website: e.website,
          jsonUrl: e.jsonUrl,
          hidden: hidden,
        );
      }
      return e;
    }).toList();
    unawaited(set(value));
  }

  Future<void> set(List<Repo> value) async {
    // GLITCH
    final before = state;
    await settingsRepository.update((s) => editRepositoriesGlitch(s, before, value));
    if (!ref.mounted) return;
    state = build(itemType);
    for (final type in ItemType.values) {
      if (type != itemType) ref.invalidate(extensionsRepoStateProvider(type));
      unawaited(_refreshSources(type));
    }
  }

  Future<void> _refreshSources(ItemType itemType) async {
    if (!ref.mounted) return;
    try {
      final refresh = ref.refresh(
        fetchItemSourcesListProvider(
          id: null,
          reFresh: true,
          itemType: itemType,
        ).future,
      );
      await refresh;
    } catch (error, stackTrace) {
      recordError(error, stack: stackTrace, source: 'browse_state_provider');
    }
  }
}

@riverpod
class AutoUpdateExtensionsState extends _$AutoUpdateExtensionsState {
  @override
  bool build() {
    return settingsRepository.current.autoExtensionsUpdates ?? false;
  }

  void set(bool value) {
    state = value;
    settingsRepository.update((s) => s.autoExtensionsUpdates = value);
  }
}

@riverpod
class CheckForExtensionsUpdateState extends _$CheckForExtensionsUpdateState {
  @override
  bool build() {
    return settingsRepository.current.checkForExtensionUpdates ?? true;
  }

  void set(bool value) {
    state = value;
    settingsRepository.update((s) => s.checkForExtensionUpdates = value);
  }
}

@riverpod
Future<Repo?> getRepoInfos(Ref ref, {required String jsonUrl}) async {
  final http = MClient.init(reqcopyWith: repoRequestGlitch); // GLITCH
  final cleanUrl = jsonUrl.trim();

  // Normalize URLs that don't end with a file name (e.g. https://aidoku-community.github.io/sources)
  final urlsToTry = <String>[cleanUrl];
  final path = Uri.parse(cleanUrl).path; // GLITCH
  if (!path.endsWith('.json') && !path.endsWith('.pb')) {
    // GLITCH
    for (final path in ['index.min.json', 'repo.json', 'index.json', 'index_v2.json']) {
      urlsToTry.add(repoChildGlitch(cleanUrl, path));
    }
  }

  // 1. Try ExtensionStoreService (.pb, NetworkExtensionStore JSON, Aidoku JSON index, legacy JSON store)
  for (final url in urlsToTry) {
    try {
      final result = await ExtensionStoreService.fetchStore(url, http);
      if (result != null &&
          (result.sources.isNotEmpty || result.name.isNotEmpty)) {
        String repoName = result.name;
        if (repoName.isEmpty ||
            repoName.endsWith('.json') ||
            repoName == '.dist' ||
            repoName == 'dist') {
          repoName = _inferRepoName(Uri.parse(url));
        }
        return classifyRepoGlitch(Repo( // GLITCH
          name: repoName,
          website: result.website ?? url,
          jsonUrl: privateRepoGlitch(url) ? url : result.indexUrl,
        ), result.sources);
      }
    } catch (error, stackTrace) {
      recordError(error.runtimeType, stack: stackTrace, source: 'browse_state_provider'); // GLITCH
    }
  }

  // 2. Fallback for custom / legacy JSON list format
  for (final url in urlsToTry) {
    try {
      final res = await http.get(Uri.parse(url));
      if (_checkValidUrl(res)) {
        Map<String, dynamic> infos = {};
        final match = RegExp(r'^(.*)/[^/]+\.json$').firstMatch(url);
        if (match != null) {
          String baseUrl = match.group(1)!;
          try {
            final repoRes = await http.get(Uri.parse("$baseUrl/repo.json"));
            if (repoRes.statusCode == 200) {
              final decoded = jsonDecode(repoRes.body);
              if (decoded is Map<String, dynamic>) {
                infos.addAll(decoded);
              }
            }
          } catch (error, stackTrace) {
            recordError(
              error.runtimeType, // GLITCH
              stack: stackTrace,
              source: 'browse_state_provider',
            );
          }
        }
        infos["jsonUrl"] = url;
        final repo = Repo.fromJson(infos);
        if (repo.name == null ||
            repo.name!.isEmpty ||
            repo.name!.endsWith('.json') ||
            repo.name == '.dist' ||
            repo.name == 'dist') {
          repo.name = _inferRepoName(Uri.parse(url));
        }
        return repo;
      }
    } catch (error, stackTrace) {
      recordError(error.runtimeType, stack: stackTrace, source: 'browse_state_provider'); // GLITCH
    }
  }

  return null;
}

String _inferRepoName(Uri uri) {
  if (uri.host == 'raw.githubusercontent.com' && uri.pathSegments.length >= 2) {
    return uri.pathSegments[1];
  }
  final segments = uri.pathSegments
      .where(
        (s) =>
            s.isNotEmpty &&
            !s.endsWith('.json') &&
            s != '.dist' &&
            s != 'dist' &&
            s != 'build' &&
            s != '.build',
      )
      .toList();
  return segments.lastOrNull ?? uri.host;
}

bool _checkValidUrl(Response res) {
  try {
    final decoded = jsonDecode(res.body);
    if (decoded is List) {
      final first = decoded.firstOrNull;
      if (first is Map && (first['name'] != null || first['site'] != null)) {
        return true;
      }
      final sourceList = decoded.map((e) => Source.fromJson(e));
      if (sourceList.firstOrNull?.name != null) {
        return true;
      }
    } else if (decoded is Map && decoded['sources'] is List) {
      return true;
    }
  } catch (err, stackTrace) {
    recordError(err.runtimeType, stack: stackTrace, source: 'browse_state_provider'); // GLITCH
    return false;
  }
  return false;
}
