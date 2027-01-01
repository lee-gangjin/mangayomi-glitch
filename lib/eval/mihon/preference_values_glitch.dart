import 'package:mangayomi/eval/model/source_preference.dart';

final refreshedMihonPreferencesGlitch = Expando<List<SourcePreference>>();

List<SourcePreference> mergeMihonPreferencesGlitch(
  List<SourcePreference> current,
  List<SourcePreference> updated,
) {
  final saved = {for (final p in current) p.key: p};
  for (final p in updated) {
    final previous = saved[p.key];
    if (previous == null) continue;
    final old = previous.listPreference;
    final next = p.listPreference;
    final index = old?.valueIndex;
    if (next != null && old != null && index != null) {
      final value = old.entryValues?.elementAtOrNull(index);
      final selected = value == null
          ? -1
          : next.entryValues?.indexOf(value) ?? -1;
      next.valueIndex = selected < 0 ? null : selected;
    } else if (p.editTextPreference != null &&
        previous.editTextPreference != null) {
      p.editTextPreference!.value = previous.editTextPreference!.value;
    } else if (p.checkBoxPreference != null &&
        previous.checkBoxPreference != null) {
      p.checkBoxPreference!.value = previous.checkBoxPreference!.value;
    } else if (p.switchPreferenceCompat != null &&
        previous.switchPreferenceCompat != null) {
      p.switchPreferenceCompat!.value = previous.switchPreferenceCompat!.value;
    } else if (p.multiSelectListPreference != null &&
        previous.multiSelectListPreference != null) {
      final choices = p.multiSelectListPreference!.entryValues ?? [];
      p.multiSelectListPreference!.values = previous
          .multiSelectListPreference!
          .values
          ?.where(choices.contains)
          .toList();
    }
  }
  return updated;
}

List<SourcePreference> editedMihonPreferencesGlitch(
  List<SourcePreference> current,
  String? key,
  String value,
) => [
  for (final p in current)
    p.key == key && p.editTextPreference != null
        ? (SourcePreference.fromJson(p.toJson())
            ..editTextPreference!.value = value)
        : p,
];
