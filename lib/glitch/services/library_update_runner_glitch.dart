import 'package:mangayomi/glitch/services/isolate_service_glitch.dart';
import 'package:mangayomi/glitch/services/library_update_activity_glitch.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/repositories/chapter_repository.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:mangayomi/services/background_work/background_work.dart';
import 'package:mangayomi/glitch/services/library_update_concurrency_glitch.dart';
import 'package:mangayomi/services/library_update_rules.dart';
import 'package:mangayomi/services/library_updater.dart';
import 'package:mangayomi/services/update_manga_detail_providers.dart';

Future<LibraryUpdateResult?> runLibraryUpdateWithDownloadsGlitch({
  required Ref ref,
  required List<Manga> mangaList,
  required String itemtype,
  required bool Function() cancelled,
  required Future<int> Function(Manga, Set<int?>) queueNewChapters,
  void Function(int, int, int)? onProgress,
}) async {
  await ref.read(libraryUpdateConfigGlitchProvider.notifier).ready;
  final config = ref.read(libraryUpdateConfigGlitchProvider);
  final settings = settingsRepository.current;
  var queued = 0;
  Manga? last;
  BackgroundWork.begin(BackgroundWorkKind.libraryUpdate);
  LibraryUpdateActivityGlitch.report(0, 0, mangaList.length);
  try {
    final failures = await runLibraryUpdateGlitch(
      mangaList: mangaList,
      concurrency: config.concurrency,
      perSource: config.perSource,
      itemtype: itemtype,
      cancelled: cancelled,
      onDone: (manga) => last = manga,
      onProgress: (done, failed, total) {
        onProgress?.call(done, failed, total);
        LibraryUpdateActivityGlitch.report(done, failed, total);
        BackgroundWork.report(
          BackgroundWorkKind.libraryUpdate,
          BackgroundWorkProgress(done: done, total: total, detail: last?.name),
        );
      },
      update: (manga) async {
        final before =
            settings.downloadNewChapters == true &&
                downloadsNewChaptersOf(
                  manga,
                  included: settings.downloadNewChaptersCategories ?? const [],
                  excluded:
                      settings.downloadNewChaptersExcludedCategories ??
                      const [],
                )
            ? {
                for (final c in chapterRepository.getAllByMangaId(manga.id))
                  c.id,
              }
            : const <int?>{};
        await runBackgroundExtensionGlitch(
          () => ref.read(
            updateMangaDetailProvider(
              mangaId: manga.id,
              isInit: false,
              showToast: false,
            ).future,
          ),
        );
        if (before.isNotEmpty) {
          final count = await queueNewChapters(manga, before);
          queued += count;
        }
      },
    );
    return LibraryUpdateResult(failures: failures, queued: queued);
  } finally {
    BackgroundWork.end(BackgroundWorkKind.libraryUpdate);
    LibraryUpdateActivityGlitch.end();
  }
}
