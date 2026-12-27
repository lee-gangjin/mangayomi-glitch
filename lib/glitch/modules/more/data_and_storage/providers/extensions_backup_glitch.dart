import 'package:mangayomi/glitch/services/extension_repositories_glitch.dart';
import 'package:mangayomi/glitch/utils/locale_glitch.dart';
import 'package:flutter/widgets.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:mangayomi/repositories/source_repository.dart';

List<int> backupOptionsGlitch(List<int>? saved) =>
    saved ?? const [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10];

String extensionBackupLabelGlitch(BuildContext context) =>
    context.koGlitch ? '확장 및 저장소' : 'Extensions and repositories';

Map<String, dynamic> backupExtensionRepositoriesGlitch(Settings settings) => {
  'mangaExtensionsRepo':
      settings.mangaExtensionsRepo?.map((r) => r.toJson()).toList() ?? [],
  'animeExtensionsRepo':
      settings.animeExtensionsRepo?.map((r) => r.toJson()).toList() ?? [],
  'novelExtensionsRepo':
      settings.novelExtensionsRepo?.map((r) => r.toJson()).toList() ?? [],
};

void restoreExtensionRepositoriesGlitch(
  Map<String, dynamic> backup, {
  required bool merge,
  Settings? legacy,
}) {
  final section = backup['extension_repositories'];
  if (section == null && (!merge || legacy == null)) return;
  List<Repo>? decode(Object? value) => value is String
      ? [Repo(jsonUrl: value)]
      : (value as List?)
            ?.map((row) => Repo.fromJson(Map<String, dynamic>.from(row as Map)))
            .toList();
  final incoming = section == null
      ? legacy!
      : Settings(
          mangaExtensionsRepo: decode((section as Map)['mangaExtensionsRepo']),
          animeExtensionsRepo: decode(section['animeExtensionsRepo']),
          novelExtensionsRepo: decode(section['novelExtensionsRepo']),
        );
  final current = settingsRepository.currentOrNull ?? Settings();
  List<Repo>? combine(List<Repo>? existing, List<Repo>? restored) {
    if (restored == null) return existing;
    return distinctReposGlitch([if (merge) ...?existing, ...restored]);
  }

  settingsRepository.putSync(
    current
      ..mangaExtensionsRepo = combine(
        current.mangaExtensionsRepo,
        incoming.mangaExtensionsRepo,
      )
      ..animeExtensionsRepo = combine(
        current.animeExtensionsRepo,
        incoming.animeExtensionsRepo,
      )
      ..novelExtensionsRepo = combine(
        current.novelExtensionsRepo,
        incoming.novelExtensionsRepo,
      ),
  );
}

void mergeBackupExtensionsGlitch(List<Source>? extensions) {
  final restored = <int, Source>{};
  for (final incoming in extensions ?? <Source>[]) {
    if (incoming.id == null || incoming.isAdded != true) continue;
    if (restored.containsKey(incoming.id)) continue;
    final existing = sourceRepository.getById(incoming.id!);
    if (existing != null &&
        (existing.isAdded == true ||
            existing.name != incoming.name ||
            existing.sourceCodeLanguage != incoming.sourceCodeLanguage)) {
      continue;
    }
    restored[incoming.id!] = incoming;
  }
  if (restored.isNotEmpty) {
    sourceRepository.putAllSync(restored.values.toList());
  }
}

void replaceBackupExtensionsGlitch(List<Source>? extensions) {
  if (extensions == null) return;
  sourceRepository.clearSync();
  sourceRepository.putAllSync(extensions);
}
