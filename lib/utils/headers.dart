import 'package:mangayomi/glitch/services/http/cloudflare_headers_glitch.dart'; // GLITCH
import 'package:mangayomi/glitch/services/http/request_pace_glitch.dart'; // GLITCH
import 'package:mangayomi/glitch/eval/mihon/page_glitch.dart'; // GLITCH
import 'package:mangayomi/glitch/services/wireguard/exit_route_glitch.dart'; // GLITCH
import 'package:mangayomi/glitch/services/wireguard/exit_store_glitch.dart'; // GLITCH
import 'package:isar_community/isar.dart'; // GLITCH
import 'package:mangayomi/repositories/db.dart'; // GLITCH
import 'package:mangayomi/eval/model/source_preference.dart'; // GLITCH
import 'package:mangayomi/repositories/source_preference_repository.dart'; // GLITCH
import 'dart:async';
import 'dart:convert';

import 'package:mangayomi/eval/http_response_extensions.dart';
import 'package:mangayomi/eval/lib.dart';
import 'package:mangayomi/providers/general_state_provider.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/services/source_code_errors.dart';
import 'package:mangayomi/utils/utils.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'headers.g.dart';

/// Headers are static per source version, but computing them spins up a full
/// JS/Dart extension runtime. Cache them so widget builds never pay that cost.
final _sourceHeadersCache =
    <Object, Map<String, String>>{}; // GLITCH

@riverpod
Map<String, String> headers(
  Ref ref, {
  required String source,
  required String lang,
  required int? sourceId,
// GLITCH
}) {
  // Once the last listener drops, wait before actually disposing — this is
  // what covers rapid tab-switch unmount/remount without caching forever.
  // If a new listener shows up before the timer fires, onResume cancels it.
  final link = ref.keepAlive();
  Timer? timer;
  ref.onCancel(() {
    timer = Timer(const Duration(minutes: 5), link.close);
  });
  ref.onResume(() => timer?.cancel());
  ref.onDispose(() => timer?.cancel());
  final mSource = getSource(lang, source, sourceId, installedOnly: true);

  if (mSource == null) return exitMarkerForIdGlitch(sourceId, ref); // GLITCH
  watchHeadersGlitch(ref, mSource); // GLITCH

  final cacheKey = headersKeyGlitch(mSource); // GLITCH
  final base = _sourceHeadersCache.putIfAbsent(cacheKey, () {
    final headers = <String, String>{};
    // A source whose code will not run (empty, broken, half installed) has
    // no headers of its own, but its covers still load: before, the error
    // reached every cover of it, and the calendar failed to build.
    try {
      final fromSource = mSource.headers;
      if (fromSource != null && fromSource.isNotEmpty) {
        headers.addAll((jsonDecode(fromSource) as Map).toMapStringString!);
      }
      headers.addAll(getCachedExtensionService(mSource).getHeaders()); // GLITCH
    } catch (e, stack) {
      SourceCodeErrors.report(mSource, 'Headers', e, stack);
    }
    return headers;
  });

  _trimHeadersGlitch(base, mSource); // GLITCH

  if (mSource.sourceCodeLanguage != SourceCodeLanguage.mihon) return base;

  return SourcePaceGlitch.tie(imageHeadersGlitch({'user-agent': ref.watch(userAgentStateProvider)}, base), cacheKey, (url) => mihonPaceGlitch(mSource, url), (url) => mihonImageFallbackGlitch(mSource, url), (url, gone) => mihonImageSentGlitch(mSource, url, gone)); // GLITCH
}

// GLITCH
void watchHeadersGlitch(Ref ref, Source source) {
  for (final changes in [
    isar.sources.watchObjectLazy(source.id!),
    isar.sourcePreferences.filter().sourceIdEqualTo(source.id).watchLazy(),
    isar.sourcePreferenceStringValues
        .filter()
        .sourceIdEqualTo(source.id)
        .watchLazy(),
  ]) {
    final subscription = changes.listen((_) => ref.invalidateSelf());
    ref.onDispose(subscription.cancel);
  }
  ref.watch(sourceExitGlitchProvider);
}

Object headersKeyGlitch(Source source) {
  final properties = source.toMSource().toJson();
  final preferences = sourcePreferenceRepository.getAllForSource(source.id)
    ..sort((a, b) => (a.key ?? '').compareTo(b.key ?? ''));
  var strings = <SourcePreferenceStringValue>[];
  try {
    strings =
        isar.sourcePreferenceStringValues
            .filter()
            .sourceIdEqualTo(source.id)
            .findAllSync()
          ..sort((a, b) => (a.key ?? '').compareTo(b.key ?? ''));
  } catch (_) {}
  return (
    source.sourceCode?.length,
    source.sourceCode.hashCode,
    jsonEncode([
      exitForSourceGlitch(source),
      properties,
      source.sourceCodeLanguage.name,
      source.version,
      source.headers,
      source.filterList,
      source.preferenceList,
      source.supportLatest,
      preferences.map((p) => p.toJson()).toList(),
      strings.map((p) => [p.key, p.value]).toList(),
    ]),
  );
}

void primeHeadersGlitch(
  Object key,
  Source source,
  Map<String, String> headers,
) {
  _sourceHeadersCache[key] = {
    if (source.headers?.isNotEmpty ?? false)
      ...(jsonDecode(source.headers!) as Map).toMapStringString!,
    ...headers,
  };
  _trimHeadersGlitch(_sourceHeadersCache[key], source);
}

void _trimHeadersGlitch([Map<String, String>? headers, Source? source]) {
  headers
    ?..removeWhere((name, _) => name.toLowerCase() == exitHeaderGlitch)
    ..addAll(exitMarkerGlitch(source));
  while (_sourceHeadersCache.length > 32) {
    _sourceHeadersCache.remove(_sourceHeadersCache.keys.first);
  }
}
