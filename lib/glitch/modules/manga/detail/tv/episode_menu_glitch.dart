import 'package:mangayomi/glitch/services/source_read_progress_glitch.dart'; // GLITCH
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/modules/manga/detail/tv/widgets/tv_key_utils.dart';
import 'package:mangayomi/modules/widgets/tv_menu.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/repositories/chapter_repository.dart';
import 'package:mangayomi/utils/extensions/chapter_extensions.dart';

class TvHoldGlitch {
  bool _held = false, _pressed = false;

  KeyEventResult? handle(
    KeyEvent event, {
    required VoidCallback tap,
    VoidCallback? hold,
  }) {
    final key = event.logicalKey;
    if (hold != null && key == LogicalKeyboardKey.contextMenu) {
      if (event is KeyDownEvent) hold();
      return KeyEventResult.handled;
    }
    if (!isTvSelectKey(key)) return null;
    if (hold == null) {
      if (event is KeyDownEvent) {
        tap();
        return KeyEventResult.handled;
      }
      return null;
    }
    if (event is KeyDownEvent) {
      _pressed = true;
      _held = false;
    } else if (event is KeyRepeatEvent) {
      _held = _pressed;
    } else if (event is KeyUpEvent) {
      if (_pressed) {
        if (_held) {
          hold();
        } else {
          tap();
        }
      }
      _pressed = false;
      _held = false;
    }
    return KeyEventResult.handled;
  }
}

Future<void> showTvEpisodeMenuGlitch(
  BuildContext context,
  WidgetRef ref, {
  required Manga manga,
  required List<Chapter> episodes,
  required Chapter episode,
}) async {
  final l10n = context.l10n;
  final index = episodes.indexOf(episode);
  final read = episode.isRead ?? false;
  final bookmarked = episode.isBookmarked ?? false;
  final below = index >= 0 && index < episodes.length - 1;
  final picked = await showTvMenu(
    context,
    title: episode.name ?? '',
    options: [
      TvMenuOption(
        read ? l10n.mark_as_unread : l10n.mark_as_read,
        icon: read ? Symbols.remove_done_rounded : Symbols.done_all_rounded,
      ),
      if (below)
        TvMenuOption(l10n.mark_below_as_read, icon: Symbols.done_rounded),
      TvMenuOption(
        bookmarked ? l10n.remove_bookmark : l10n.bookmark,
        icon: bookmarked
            ? Symbols.bookmark_remove_rounded
            : Symbols.bookmark_add_rounded,
      ),
    ],
  );
  if (picked == null) return;
  final now = DateTime.now().millisecondsSinceEpoch;
  if (picked == 0) {
    episode.isRead = !read;
    if (read) episode.lastPageRead = "1";
    episode.updatedAt = now;
    episode.manga.value = manga;
    if (!read) episode.updateTrackChapterRead(ref);
    await chapterRepository.putReadGlitch([episode], manga: manga);
    return;
  }
  if (below && picked == 1) {
    final updated = <Chapter>[];
    for (final chapter in episodes.skip(index + 1)) {
      if (chapter.isRead == true) continue;
      chapter.isRead = true;
      chapter.lastPageRead = "1";
      chapter.updatedAt = now;
      chapter.manga.value = manga;
      updated.add(chapter);
    }
    if (updated.isNotEmpty) {
      updated.first.updateTrackChapterRead(ref);
    }
    await chapterRepository.putReadGlitch(updated, manga: manga);
    return;
  }
  episode.isBookmarked = !bookmarked;
  episode.updatedAt = now;
  episode.manga.value = manga;
  await chapterRepository.putAll([episode]);
}
