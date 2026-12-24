part of '../../utils/headers.dart';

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
