import 'package:mangayomi/glitch/modules/reader_common/history_manga_glitch.dart'; // GLITCH
import 'package:mangayomi/glitch/services/app_exit_glitch.dart'; // GLITCH
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/history.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/repositories/history_repository.dart';
import 'package:mangayomi/repositories/chapter_repository.dart';
import 'package:mangayomi/repositories/manga_repository.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:mangayomi/utils/extensions/manga_extensions.dart';

/// Shared navigation and history logic used by [ReaderController],
/// [NovelReaderController], and [AnimeStreamController].
///
/// Concrete classes must satisfy the single abstract member [chapter].
/// The Riverpod-generated base class already exposes the build parameter as a
/// getter, so no extra boilerplate is needed in normal cases.
///
/// [incognitoMode] and [getIsarSetting] are concrete in the mixin but can be
/// overridden — [ReaderController] overrides [getIsarSetting] to add caching.
mixin ChapterControllerMixin {
  // ---------------------------------------------------------------------------
  // Contract – provided by the Riverpod-generated superclass
  // ---------------------------------------------------------------------------

  /// The current chapter or episode.
  Chapter get chapter;

  // ---------------------------------------------------------------------------
  // Basic helpers
  // ---------------------------------------------------------------------------

  Manga getManga() => chapter.manga.value!;

  // Declared as a getter so concrete classes can override with a `final` field
  // (which is more efficient since incognito status never changes mid-session).
  bool get incognitoMode => settingsRepository.current.incognitoMode!;

  bool get hasNextChapter {
    final idx = getChapterIndex();
    return idx.$1 < getChaptersLength(idx.$2) - 1;
  }

  bool get hasPreviousChapter => getChapterIndex().$1 > 0;

  Settings getIsarSetting() => settingsRepository.current;

  String getMangaName() => getManga().name!;
  String getChapterTitle() => chapter.name!;

  // ---------------------------------------------------------------------------
  // Chapter / episode navigation
  // ---------------------------------------------------------------------------

  (int, bool) getChapterIndex() => _chapterIndexWithOffset(0);
  Chapter getPrevChapter() => _chapterWithOffset(-1);
  Chapter getNextChapter() => _chapterWithOffset(1);

  /// Finds this [chapter] in either the filtered list or the raw list and
  /// returns [index + offset]. The boolean indicates whether the filtered list
  /// was used (true) or the full list (false).
  (int, bool) _chapterIndexWithOffset(int offset) {
    final manga = getManga();

    int? findIn(List<Chapter> list) {
      for (var i = 0; i < list.length; i++) {
        if (list[i].id == chapter.id) return i + offset;
      }
      return null;
    }

    final index = findIn(manga.getChapterListForReading(current: chapter));
    if (index != null) return (index, true);
    // Fallback to raw list if chapter was filtered out.
    final all = manga.chapters.toList();
    return (findIn(all)!, false);
  }

  Chapter _chapterWithOffset(int offset) {
    final idx = _chapterIndexWithOffset(offset);
    final list = idx.$2
        ? getManga().getChapterListForReading(current: chapter)
        : getManga().chapters.toList();
    if (idx.$1 < 0 || idx.$1 >= list.length) {
      throw RangeError('No chapter at offset $offset from ${chapter.id}');
    }
    return list[idx.$1];
  }

  int getChaptersLength(bool isInFilterList) => isInFilterList
      ? getManga().getChapterListForReading(current: chapter).length
      : getManga().chapters.length;

  // ---------------------------------------------------------------------------
  // History
  // ---------------------------------------------------------------------------

  /// Writes a history entry for the current chapter/episode and bumps the
  /// parent manga/anime's [lastRead] timestamp.
  ///
  /// [elapsedSeconds] accumulates watch/reading time; pass 0 to skip that
  /// field (the caller is responsible for tracking wall-clock deltas).
  Future<void> setHistoryUpdate({int elapsedSeconds = 0}) =>
      AppExitGlitch.track(_setHistoryUpdateGlitch(elapsedSeconds)); // GLITCH

  Future<void> _setHistoryUpdateGlitch(int elapsedSeconds) async { // GLITCH
    if (incognitoMode) return;
    // Final history saving may outlive provider disposal.
    final release = chapterRepository.retainForReading(chapter);
    try {
      final manga = getManga();
      final now = DateTime.now().millisecondsSinceEpoch;
      final nowStr = now.toString();

      await historyRepository.writeTransaction(() {
        final m = historyMangaGlitch(chapter); // GLITCH
        m.lastRead = now;
        m.updatedAt = now;
        mangaRepository.putSync(m);

        final existing = historyRepository.findFirstByMangaId(manga.id);
        final History history;
        if (existing == null) {
          history = History(
            mangaId: manga.id,
            date: nowStr,
            itemType: manga.itemType,
            chapterId: chapter.id,
          )..chapter.value = chapter;
        } else {
          history = existing
            ..chapterId = chapter.id
            ..chapter.value = chapter
            ..date = nowStr;
        }

        if (elapsedSeconds > 0) {
          history.readingTimeSeconds =
              (history.readingTimeSeconds ?? 0) + elapsedSeconds;
        }
        history.updatedAt = now;
        historyRepository.putSync(history);
        history.chapter.saveSync();
      });
    } finally {
      release();
    }
  }
}
