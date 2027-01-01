Map<int, T> decodeEnumMapGlitch<T extends Enum>(Object? raw, List<T> values) {
  if (raw is! Map) return {};
  final result = <int, T>{};
  for (final entry in raw.entries) {
    final id = int.tryParse(entry.key.toString());
    final value = values
        .where((value) => value.name == entry.value)
        .firstOrNull;
    if (id != null && value != null) result[id] = value;
  }
  return result;
}

Map<String, String> encodeEnumMapGlitch<T extends Enum>(Map<int, T> values) => {
  for (final entry in values.entries) '${entry.key}': entry.value.name,
};
