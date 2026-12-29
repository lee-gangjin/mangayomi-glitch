import 'package:mangayomi/glitch/services/source_read_progress_glitch.dart'; // GLITCH
import 'package:mangayomi/glitch/services/reader/manga_resume_glitch.dart'; // GLITCH
import 'package:mangayomi/glitch/services/extension_reading_glitch.dart'; // GLITCH
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/providers/reader_state_provider.dart';
import 'package:mangayomi/utils/chapter_recognition.dart';
import 'package:mangayomi/modules/reader_common/mixins/chapter_reader_settings_mixin.dart';
import 'package:mangayomi/modules/reader_common/mixins/chapter_controller_mixin.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/repositories/chapter_repository.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:mangayomi/modules/more/settings/downloads/providers/downloads_state_provider.dart';
import 'package:mangayomi/utils/extensions/chapter_extensions.dart';
import 'package:mangayomi/services/download_manager/delete_after_reading.dart';
import 'package:mangayomi/utils/extensions/manga_extensions.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
part 'reader_controller_provider.g.dart';

BoxFit getBoxFit(ScaleType scaleType) {
  return switch (scaleType) {
    ScaleType.fitHeight => BoxFit.fitHeight,
    ScaleType.fitWidth => BoxFit.fitWidth,
    ScaleType.fitScreen => BoxFit.contain,
    ScaleType.originalSize => BoxFit.cover,
    ScaleType.smartFit => BoxFit.contain,
    _ => BoxFit.cover,
  };
}

@riverpod
class ReaderController extends _$ReaderController
    with ChapterControllerMixin, ChapterReaderSettingsMixin {
  @override
  KeepAliveLink build({required Chapter chapter}) {
    _sessionChapter = chapterRepository.resolveForReading(chapter);
    ref.onDispose(chapterRepository.retainForReading(this.chapter));
    ref.onDispose(sourceReadSessionGlitch.close); // GLITCH
    _keepAliveLink = ref.keepAlive();
    return _keepAliveLink!;
  }

  final sourceReadSessionGlitch = SourceReaderSessionGlitch(); // GLITCH
  Chapter? _sessionChapter;
  @override
  Chapter get chapter => _sessionChapter ?? super.chapter;

  KeepAliveLink? _keepAliveLink;
  KeepAliveLink? get keepAliveLink => _keepAliveLink;

  // Keep incognitoMode as a final field so it is read from Isar only once.
  @override
  final bool incognitoMode = settingsRepository.current.incognitoMode!;

  // ---------------------------------------------------------------------------
  // Reader-specific settings
  // ---------------------------------------------------------------------------

  ReaderMode getReaderMode() {
    final personalReaderModeList =
        getIsarSetting().personalReaderModeList ?? [];
    final personalReaderMode = personalReaderModeList.where(
      (element) => element.mangaId == getManga().id,
    );
    if (personalReaderMode.isNotEmpty) {
      return personalReaderMode.first.readerMode;
    }
    // GLITCH
    return ExtensionReadingGlitch.current[getManga().sourceId] ??
        ref.read(defaultReadingModeStateProvider);
  }

  void setReaderMode(ReaderMode newReaderMode) {
    final id = getManga().id;
    // Read inside the write: a setter called right after another must not save back what the first one changed.
    settingsRepository.update(
      (s) => s.personalReaderModeList = [
        ...?s.personalReaderModeList?.where((e) => e.mangaId != id),
        PersonalReaderMode()
          ..mangaId = id
          ..readerMode = newReaderMode,
      ],
    );
    onSettingsMutated();
  }

  // ---------------------------------------------------------------------------
  // Page tracking
  // ---------------------------------------------------------------------------

  int? _cachedPageLength;
  int getCachedPageLength([List fallback = const []]) {
    return _cachedPageLength ??= getPageLength(fallback);
  }

  bool? _cachedIsContinuousLike;
  bool getCachedIsContinuousLike() {
    return _cachedIsContinuousLike ??= getReaderMode().isVerticalContinuous;
  }

  int getPageIndex() => mangaResumePageGlitch(chapter, incognito: incognitoMode); // GLITCH

  int getPageLength(List pages) {
    return pages.length;
  }

  int? _lastSavedIndex;
  void setPageIndex(
    int newIndex,
    bool save, [
    List pageUrlsFallback = const [],
  ]) {
    saveCompletedMangaPageGlitch(chapter, newIndex, save: save, incognito: incognitoMode, sourceSession: sourceReadSessionGlitch, pages: pageUrlsFallback.length); // GLITCH
    if (chapter.isRead! || incognitoMode) return;
    final pageLength = getCachedPageLength(pageUrlsFallback);
    if (pageLength == 0 || (!save && newIndex == _lastSavedIndex)) return;
    _lastSavedIndex = newIndex;
    final isContinuousLike = getCachedIsContinuousLike();
    final isRead = isContinuousLike
        ? (newIndex + 2) >= pageLength - 1
        : (newIndex + 2) >= pageLength;
    if (isRead || save) {
      void executeSave() {
        if (chapter.isRead! || incognitoMode) return;
        List<ChapterPageIndex>? chapterPageIndexs = [];
        for (var chapterPageIndex
            in getIsarSetting().chapterPageIndexList ?? []) {
          if (chapterPageIndex.chapterId != chapter.id &&
              (chapterPageIndex.index ?? 0) > 0) {
            chapterPageIndexs.add(chapterPageIndex);
          }
        }
        if (newIndex > 0) { // GLITCH
          chapterPageIndexs.add(
            ChapterPageIndex()
              ..chapterId = chapter.id
              ..index = newIndex,
          );
        }
        if (!ref.mounted) return;
        final autoReadDuplChap = ref.read(
          autoReadDuplicateChaptersStateProvider,
        );
        final now = DateTime.now().millisecondsSinceEpoch;
        final List<Chapter> siblings = [];
        if (isRead && autoReadDuplChap) {
          final manga = chapter.manga.value;
          if (manga != null) {
            final chapterNumber = ChapterRecognition().parseChapterNumber(
              manga.name!,
              chapter.name!,
            );
            for (final c in manga.chapters) {
              if (c.id == chapter.id || (c.isRead ?? false)) continue;
              final n = ChapterRecognition().parseChapterNumber(
                manga.name!,
                c.name!,
              );
              if (n == chapterNumber) {
                c.isRead = true;
                c.lastPageRead = '1';
                c.updatedAt = now;
                siblings.add(c);
              }
            }
          }
        }
        final chap = chapter;
        final saveGlitch = chapterRepository.writeTransaction(() { // GLITCH
          settingsRepository.putSync(
            getIsarSetting()
              ..chapterPageIndexList = chapterPageIndexs
              ..updatedAt = now,
          );
          chap.isRead = sourceReaderReadStateGlitch(chap, isRead); // GLITCH
          chap.lastPageRead = isRead ? '1' : (newIndex + 1).toString();
          chap.updatedAt = now;
          chapterRepository.putSync(chap);
          if (siblings.isNotEmpty) chapterRepository.putAllSync(siblings);
        });
        sourceReadSessionGlitch.saved(saveGlitch, chap, newIndex + 1, pageLength, siblings); // GLITCH
        onSettingsMutated();
        if (isRead) {
          chapter.updateTrackChapterRead(ref);
          if (ref.read(deleteDownloadAfterReadingStateProvider)) {
            // Not now: the reader still shows this chapter, and may still
            // show the earlier ones it keeps loaded.
            final target = chapterToDeleteAfterReading(
              getManga().getChapterListForReading(),
              chapter,
              slot: ref.read(deleteAfterReadingSlotStateProvider),
              deleteBookmarked: ref.read(
                deleteBookmarkedAfterReadingStateProvider,
              ),
            );
            if (target != null) PendingDownloadDeletions.add(target);
          }
        }
      }

      if (save) {
        executeSave();
      } else {
        Future.microtask(executeSave);
      }
      return;
    }
  }
}
