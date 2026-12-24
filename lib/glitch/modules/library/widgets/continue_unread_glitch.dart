import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/glitch/modules/library/providers/library_counts_glitch.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/utils/extensions/manga_extensions.dart';

int continueUnreadGlitch(WidgetRef ref, Manga entry, Settings settings) {
  final id = entry.id;
  final unread = ref.watch(
    libraryCountsGlitchProvider.select(
      (value) => value.asData?.value
          .of(id)
          .unread(scanlatorFilterGlitch(settings, id)),
    ),
  );
  return unread ?? unreadCountGlitch(entry, settings);
}

int unreadCountGlitch(Manga entry, Settings settings) {
  if (!entry.chapters.isAttached || entry.chapters.isLoaded) {
    return entry.unreadChaptersCount(settings);
  }
  final unread = entry.chapters.filter().not().isReadEqualTo(true);
  final hidden = scanlatorFilterGlitch(settings, entry.id);
  return hidden.isEmpty
      ? unread.countSync()
      : unread
            .not()
            .anyOf(hidden, (q, name) => q.scanlatorEqualTo(name))
            .countSync();
}
