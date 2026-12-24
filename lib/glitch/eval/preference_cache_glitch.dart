part of '../../eval/lib.dart';

void invalidateExtensionPreferencesGlitch(Set<int> sourceIds) {
  for (final key in _serviceCache.keys.toList()) {
    if (sourceIds.contains(int.tryParse(key.split('|').first))) {
      _serviceCache.remove(key)?.dispose();
    }
  }
}

String extensionCacheFingerprintGlitch(Source source) => jsonEncode([
  source.toMSource().toJson(),
  source.sourceCodeLanguage.name,
  source.itemType.name,
  source.headers,
  source.preferenceList,
  source.originApprovalGlitch,
  source.filterList,
  source.supportLatest,
  ExitRouteGlitch.current,
]);
