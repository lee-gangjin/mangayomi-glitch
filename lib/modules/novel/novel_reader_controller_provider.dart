import 'package:mangayomi/src/rust/api/epub.dart'; // GLITCH
import 'package:mangayomi/services/get_html_content.dart'; // GLITCH
import 'package:mangayomi/modules/novel/utils/novel_paginator.dart'; // GLITCH
import 'package:flutter_riverpod/flutter_riverpod.dart'; // GLITCH
import 'dart:async'; // GLITCH
import 'package:mangayomi/glitch/services/novel_defaults_glitch.dart'; // GLITCH
import 'package:mangayomi/glitch/services/reader/novel_progress_glitch.dart'; // GLITCH
import 'package:mangayomi/repositories/chapter_repository.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/utils/extensions/chapter_extensions.dart';
import 'package:mangayomi/modules/reader_common/mixins/chapter_reader_settings_mixin.dart';
import 'package:mangayomi/modules/reader_common/mixins/chapter_controller_mixin.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
part 'novel_reader_controller_provider.g.dart';

@riverpod
class NovelReaderController extends _$NovelReaderController
    with ChapterControllerMixin, ChapterReaderSettingsMixin {
  @override
  void build({required Chapter chapter}) {
    _sessionChapter = chapterRepository.resolveForReading(chapter);
    ref.onDispose(chapterRepository.retainForReading(this.chapter));
    _progressGlitch = NovelProgressGlitch(
      this.chapter,
      incognito: incognitoMode,
      onRead: (c) {
        if (ref.mounted) c.updateTrackChapterRead(ref);
      },
    ); // GLITCH
    ref.onDispose(_progressGlitch.close); // GLITCH
  }

  late NovelProgressGlitch _progressGlitch; // GLITCH

  Chapter? _sessionChapter;
  @override
  Chapter get chapter => _sessionChapter ?? super.chapter;

  // Keep incognitoMode as a final field (read once, not on every access).
  @override
  final bool incognitoMode = settingsRepository.current.incognitoMode!;

  // ---------------------------------------------------------------------------
  // Reader mode
  // ---------------------------------------------------------------------------

  ReaderMode getReaderMode() {
    final personalReaderModeList =
        getIsarSetting().personalReaderModeList ?? [];
    final personalReaderMode = personalReaderModeList.where(
      (element) => element.mangaId == getManga().id,
    ).firstOrNull;
    if (personalReaderMode != null) {
      return personalReaderMode.readerMode;
    }
    return novelDefaultReaderModeGlitch(); // GLITCH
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
  // Scroll-position tracking
  // ---------------------------------------------------------------------------

  void setChapterOffset(double newOffset, double maxOffset, bool save) {
    _progressGlitch.update(newOffset, maxOffset, immediate: save); // GLITCH
  }
}

// GLITCH
final novelChapterContentProviderGlitch = FutureProvider.autoDispose
    .family<(String, EpubNovel?), int>((ref, id) async {
      final result = await ref.watch(
        getHtmlContentProvider(chapter: chapterRepository.getById(id)).future,
      );
      if (!ref.mounted) return result;
      final keep = ref.keepAlive();
      ref.onCancel(keep.close);
      final expiry = Timer(const Duration(seconds: 2), keep.close);
      ref.onDispose(expiry.cancel);
      return result;
    });

final novelPreparedChapterProviderGlitch = Provider.autoDispose((ref) {
  return NovelPreparedChapterGlitch();
});

class NovelPreparedChapterGlitch {
  final paginations = <Object, NovelPaginationResult>{};
  final _translations = <Object, String>{};
  final _chapterIds = <Object, int>{};

  NovelPaginationResult? pagesFor(Object key) => paginations[key];
  String? translationFor(Object key) => _translations[key];

  void savePages(
    Object key,
    NovelPaginationResult result, {
    required int chapterId,
  }) {
    _chapterIds[key] = chapterId;
    paginations.remove(key);
    paginations[key] = result;
    while (paginations.length > 2) {
      _chapterIds.remove(paginations.keys.first);
      paginations.remove(paginations.keys.first);
    }
  }

  void saveTranslation(Object key, String html, {required int chapterId}) {
    _chapterIds[key] = chapterId;
    _translations.remove(key);
    _translations[key] = html;
    while (_translations.length > 2) {
      _chapterIds.remove(_translations.keys.first);
      _translations.remove(_translations.keys.first);
    }
  }

  void clearTranslation() {
    _chapterIds.clear();
    _translations.clear();
    paginations.clear();
  }

  void discardChapter(int id) {
    for (final key in _chapterIds.keys.toList()) {
      if (_chapterIds[key] != id) continue;
      paginations.remove(key);
      _translations.remove(key);
      _chapterIds.remove(key);
    }
  }
}
