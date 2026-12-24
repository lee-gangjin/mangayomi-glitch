import 'package:mangayomi/glitch/eval/mihon/detail_glitch.dart';
import 'package:collection/collection.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/eval/model/m_manga.dart';
import 'package:mangayomi/main.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/history.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/models/track.dart';
import 'package:mangayomi/models/update.dart';
import 'package:mangayomi/repositories/db_write_queue.dart';
import 'package:mangayomi/glitch/services/live_sync/codec_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/apply_glitch.dart';
import 'package:mangayomi/glitch/repositories/live_sync_journal_glitch.dart';
import 'package:mangayomi/utils/chapter_recognition.dart';
import 'package:mangayomi/utils/extensions/string_extensions.dart';

Future<bool> migrateLibraryItemGlitch(
  Manga original,
  MManga selected,
  MManga preview,
  Source source,
) async {
  if (preview is MihonDetailGlitch && preview.chapterFailure != null) {
    throw preview.chapterAccessError;
  }
  if (original.isLocalArchive == true) return false;
  await dbWriteQueue.run(
    () => isar.writeTxnSync(() {
      final old = isar.mangas.getSync(original.id!);
      if (old == null) throw StateError('Migration source no longer exists');
      final url = preview.link.trimmedOrDefault(selected.link);
      if (url == null) throw StateError('Migration destination has no URL');
      final candidates = isar.mangas
          .filter()
          .sourceIdEqualTo(source.id)
          .itemTypeEqualTo(source.itemType)
          .findAllSync();
      final existing = candidates.where((m) {
        if (m.link == url) return true;
        try {
          return normalizeLiveSyncURLGlitch(m.link ?? '') ==
              normalizeLiveSyncURLGlitch(url);
        } catch (_) {
          return false;
        }
      }).firstOrNull;
      final target =
          existing ??
          (Manga.fromJson(old.toJson())
            ..id = Isar.autoIncrement
            ..clientId = null);
      final now = DateTime.now().millisecondsSinceEpoch;
      final image = preview.imageUrl.trimmedOrDefault(selected.imageUrl);
      target
        ..name =
            existing?.name ??
            preview.name.trimmedOrDefault(selected.name) ??
            old.name
        ..link = url
        ..source = source.name
        ..sourceId = source.id
        ..lang = source.lang
        ..itemType = source.itemType
        ..favorite = old.favorite == true || target.favorite == true
        ..categories = {...?old.categories, ...?target.categories}.toList()
        ..imageUrl = image == null
            ? target.imageUrl
            : image.startsWith('http')
            ? image
            : '${source.baseUrl ?? ''}/${image.getUrlWithoutDomain}'
        ..author = preview.author.trimmedOrDefault(target.author)
        ..artist = preview.artist.trimmedOrDefault(target.artist)
        ..description = preview.description.trimmedOrDefault(target.description)
        ..status = preview.status == null || preview.status == Status.unknown
            ? target.status
            : preview.status!
        ..lastUpdate = now
        ..updatedAt = now;
      final genre = preview.genre
          ?.map((g) => g.trim())
          .where((g) => g.isNotEmpty)
          .toSet()
          .toList();
      if (genre != null && genre.isNotEmpty) target.genre = genre;
      isar.mangas.liveGlitch.putSync(target);

      final recognition = ChapterRecognition();
      String? chapterKey(String? title, String? name) {
        final (season, number) = recognition.rawSeasonAndNumber(
          title ?? '',
          name ?? '',
        );
        return number == null ? null : '$season::$number';
      }

      final oldChapters = isar.chapters
          .where()
          .mangaIdEqualToAnyIsRead(old.id)
          .findAllSync()
          .sortedBy((chapter) => chapter.id!);
      final progress = <String, Chapter>{};
      for (final chapter in oldChapters) {
        final id = chapterKey(old.name, chapter.name);
        if (id != null) progress.putIfAbsent(id, () => chapter);
      }
      final chapters = {
        for (final chapter
            in isar.chapters
                .where()
                .mangaIdEqualToAnyIsRead(target.id)
                .findAllSync()
                .sortedBy((row) => row.id!))
          chapter.url: chapter,
      };
      final byNumber = <String, Chapter>{};
      final readerIndexes = <int, int>{};
      for (final item in (preview.chapters ?? []).reversed) {
        final chapterURL = item.url?.trim() ?? '';
        if (chapterURL.isEmpty) {
          throw StateError('Migration chapter has no URL');
        }
        final chapter =
            chapters[chapterURL] ??
            Chapter(mangaId: target.id, name: item.name);
        chapter
          ..name = chapters[chapterURL]?.name ?? item.name ?? ''
          ..url = chapterURL
          ..dateUpload = item.dateUpload?.toString() ?? chapter.dateUpload
          ..scanlator = item.scanlator ?? ''
          ..isFiller = item.isFiller
          ..thumbnailUrl = item.thumbnailUrl
          ..description = item.description
          ..downloadSize = item.downloadSize
          ..duration = item.duration
          ..updatedAt = now
          ..manga.value = target;
        final number = chapterKey(target.name, chapter.name);
        final prior = progress[number];
        if (prior != null) {
          chapter.isRead = chapter.isRead == true || prior.isRead == true;
          chapter.isBookmarked =
              chapter.isBookmarked == true || prior.isBookmarked == true;
          if ((chapter.lastPageRead ?? '').isEmpty) {
            chapter.lastPageRead = prior.lastPageRead;
          }
        }
        isar.chapters.liveGlitch.putSync(chapter);
        chapter.manga.saveSync();
        if (target.itemType == ItemType.manga) {
          readerIndexes[chapter.id!] = chapter.isRead == true
              ? 0
              : (int.tryParse(chapter.lastPageRead ?? '') ?? 1) - 1;
        }
        chapters[chapterURL] = chapter;
        if (number != null) byNumber.putIfAbsent(number, () => chapter);
      }
      liveSyncReaderPageIndexesGlitch(isar, readerIndexes);
      final histories = isar.historys
          .where()
          .mangaIdEqualTo(old.id)
          .sortByDateDesc()
          .findAllSync();
      if (histories.isNotEmpty && old.id != target.id) {
        final latest = histories.first;
        final prior = isar.chapters.getSync(latest.chapterId ?? -1);
        final chapter = byNumber[chapterKey(old.name, prior?.name)];
        if (chapter != null) {
          final saved = isar.historys
              .where()
              .chapterIdEqualTo(chapter.id)
              .findFirstSync();
          if (saved == null ||
              (int.tryParse(saved.date ?? '') ?? 0) <
                  (int.tryParse(latest.date ?? '') ?? 0)) {
            final history =
                saved ??
                History(
                  date: latest.date,
                  mangaId: target.id,
                  chapterId: chapter.id,
                  itemType: target.itemType,
                );
            history
              ..date = latest.date
              ..chapter.value = chapter;
            isar.historys.liveGlitch.putSync(history);
            history.chapter.saveSync();
          }
        }
      }
      if (old.id != target.id) {
        old
          ..favorite = false
          ..updatedAt = now;
        isar.mangas.liveGlitch.putSync(old);
        for (final track
            in isar.tracks
                .where()
                .mangaIdEqualToAnyItemType(old.id)
                .findAllSync()
                .sortedBy((row) => row.id!)) {
          final duplicate = isar.tracks
              .where()
              .mangaIdEqualToAnyItemType(target.id)
              .filter()
              .syncIdEqualTo(track.syncId)
              .mediaIdEqualTo(track.mediaId)
              .findAllSync()
              .sortedBy((row) => row.id!)
              .firstOrNull;
          if (duplicate != null) {
            final keep = (track.updatedAt ?? 0) > (duplicate.updatedAt ?? 0)
                ? track
                : duplicate;
            keep.lastChapterRead =
                [track.lastChapterRead, duplicate.lastChapterRead]
                    .whereType<int>()
                    .fold<int?>(null, (a, b) => a == null || b > a ? b : a);
            final oldTrackId = track.id!;
            keep.id = duplicate.id;
            keep.mangaId = target.id;
            keep.updatedAt = now;
            isar.tracks.deleteSync(oldTrackId);
            isar.tracks.putSync(keep);
          } else {
            track
              ..mangaId = target.id
              ..updatedAt = now;
            isar.tracks.putSync(track);
          }
        }
        isar.updates.where().mangaIdEqualTo(old.id).deleteAllSync();
      }
    }),
  );
  return true;
}
