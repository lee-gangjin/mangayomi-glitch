import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/repositories/source_repository.dart';

Source? getSource(
  String lang,
  String name,
  int? sourceId, {
  bool installedOnly = false,
}) {
  try {
    final byId = sourceId == null ? null : sourceRepository.getById(sourceId);
    if (byId?.sourceCode != null &&
        (!installedOnly || (byId!.isActive == true && byId.isAdded == true))) {
      return byId;
    }
    // The exact id is gone - e.g. the same source got reinstalled from a
    // different repo (mangayomi-native vs. Mihon/ApkBridge), which
    // generates a different id for what's still the same source. Fall
    // back to matching by name+lang among what's actually installed,
    // same as when a manga was never bound to a source id at all.
    return sourceRepository.findWithCodeByNameAndLang(
      name,
      lang,
      installedOnly: installedOnly,
    );
  } catch (_) {
    return null;
  }
}
