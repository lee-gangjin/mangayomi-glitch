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
    );
    if (personalReaderMode.isNotEmpty) {
      return personalReaderMode.first.readerMode;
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
