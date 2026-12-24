import 'package:mangayomi/glitch/services/wireguard/exit_route_glitch.dart'; // GLITCH
import 'package:mangayomi/glitch/services/wireguard/exit_store_glitch.dart'; // GLITCH
import 'dart:convert'; // GLITCH
import 'package:mangayomi/eval/interface.dart';
import 'package:mangayomi/models/source.dart';

import 'dart/service.dart';
import 'javascript/service.dart';
import 'mihon/service.dart';
import 'lnreader/service.dart';
import 'aidoku/service.dart';
part '../glitch/eval/preference_cache_glitch.dart'; // GLITCH

ExtensionService getExtensionService(Source source) {
  return switch (source.sourceCodeLanguage) {
    SourceCodeLanguage.dart => DartExtensionService(source),
    SourceCodeLanguage.javascript => JsExtensionService(source),
    SourceCodeLanguage.mihon => MihonExtensionService(
      source,
    ),
    SourceCodeLanguage.lnreader => LNReaderExtensionService(source),
    SourceCodeLanguage.aidoku => AidokuExtensionService(source),
  };
}

/// Creating an extension service evaluates the entire extension source, which
/// is far too slow for UI-thread paths (headers, filters, preferences, ...).
/// This keeps a small pool of live services keyed by source version so those
/// paths pay the spin-up cost once. Returned instances are shared — callers
/// must NOT dispose them; evicted instances are disposed here.
const _cachedServiceLimit = 6;
final _serviceCache = <String, ExtensionService>{};

ExtensionService getCachedExtensionService(
  Source source,
) {
  final key =
      '${source.id}|${source.version}|${source.sourceCode?.hashCode}'
      '|${extensionCacheFingerprintGlitch(source)}'; // GLITCH
  final cached = _serviceCache.remove(key);
  if (cached != null && (cached is! MihonExtensionService || cached.source.sourceCode == source.sourceCode)) { // GLITCH
    _serviceCache[key] = cached; // re-insert as most recently used
    return cached;
  }
  cached?.dispose(); // GLITCH
  final service = getExtensionService(source);
  _serviceCache[key] = service;
  if (_serviceCache.length > _cachedServiceLimit) {
    _serviceCache.remove(_serviceCache.keys.first)?.dispose();
  }
  return service;
}

Future<T> withExtensionService<T>(
  Source source,
  Future<T> Function(ExtensionService service) action,
) async {
  final service = getExtensionService(source);
  try {
    return await exitScopeGlitch(source, () => action(service)); // GLITCH
  } finally {
    service.dispose();
  }
}
