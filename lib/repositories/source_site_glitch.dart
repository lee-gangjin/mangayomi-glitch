import 'package:isar_community/isar.dart';
import 'package:mangayomi/eval/model/source_preference.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/repositories/db.dart';

Iterable<String> installedSourceUrlsGlitch() {
  final installed = isar.sources
      .filter()
      .isActiveEqualTo(true)
      .isAddedEqualTo(true);
  final ids = installed.idProperty().findAllSync();
  if (ids.isEmpty) return const [];
  final preferences = isar.sourcePreferences
      .filter()
      .anyOf(ids, (q, id) => q.sourceIdEqualTo(id))
      .findAllSync();
  return [
    ...installed.baseUrlProperty().findAllSync(),
    ...installed.apiUrlProperty().findAllSync(),
    for (final preference in preferences) ...[
      preference.editTextPreference?.value,
      if (preference.listPreference case final list?
          when (list.valueIndex ?? -1) >= 0)
        list.entryValues?.elementAtOrNull(list.valueIndex!),
    ],
  ].nonNulls.map((url) => url.trim()).where((url) => url.startsWith('http'));
}
