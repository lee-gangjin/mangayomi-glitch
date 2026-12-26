import 'package:mangayomi/glitch/services/download_engine/control_glitch.dart'; // GLITCH
import 'package:mangayomi/glitch/utils/extensions/download_leftovers_glitch.dart'; // GLITCH
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/repositories/download_repository.dart';
import 'package:mangayomi/repositories/track_repository.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/track.dart';
import 'package:mangayomi/providers/track_state_providers.dart';
import 'package:mangayomi/services/local_folders.dart';
import 'package:mangayomi/router/push_router.dart';
import 'package:mangayomi/utils/extensions/manga_extensions.dart';
import 'package:mangayomi/providers/track_providers.dart';
import 'package:mangayomi/providers/storage_provider.dart';
import 'package:mangayomi/utils/error_toast.dart';
import 'package:mangayomi/utils/chapter_recognition.dart';
import 'package:mangayomi/utils/extensions/string_extensions.dart';
import 'package:path/path.dart' as p;

extension ChapterExtension on Chapter {
  Future<void> pushToReaderView(
    BuildContext context, {
    bool ignoreIsRead = false,
  }) async {
    if (ignoreIsRead || !isRead!) {
      await pushMangaReaderView(context: context, chapter: this);
    } else {
      final filteredChaps = manga.value!.getChapterListForReading();
      bool exist = false;
      for (var filteredChap in filteredChaps) {
        if (filteredChap.toJson().toString() == toJson().toString()) {
          exist = true;
        }
        if (exist && !filteredChap.isRead!) {
          await pushMangaReaderView(context: context, chapter: filteredChap);
          return;
        }
      }
      // Nothing unread after it (the last chapter, all read, or hidden by
      // the filters): open this one again rather than do nothing.
      if (context.mounted) {
        await pushMangaReaderView(context: context, chapter: this);
      }
    }
  }

  void cancelDownloads(int? downloadId) {
    DownloadControlGlitch.cancel(id!); // GLITCH
    downloadRepository.deleteAll([id!, ?downloadId]);
  }

  Future<void> deleteDownloadedFiles() async {
    final download = downloadRepository.getById(id!);
    if (download == null) return;

    final storageProvider = StorageProvider();
    final chapterName = name!.replaceForbiddenCharacters(' ');

    final mangaDirList = <Directory>[];
    final defaultMangaDir = await storageProvider.getMangaMainDirectory(this);
    if (defaultMangaDir != null) mangaDirList.add(defaultMangaDir);

    final folders = await getAllLocalFolders();
    for (final folder in folders) {
      final folderPath = folder.path;
      if (folderPath == null || folderPath.isEmpty) continue;
      mangaDirList.add(
        Directory(
          p.join(
            folderPath,
            manga.value!.name!.replaceForbiddenCharacters('_'),
          ),
        ),
      );
    }

    for (final mangaDir in mangaDirList) {
      final chapterDir = await storageProvider.getMangaChapterDirectory(
        this,
        mangaMainDirectory: mangaDir,
      );

      for (final entity in [
        File(p.join(mangaDir.path, "$name.cbz")),
        File(p.join(mangaDir.path, "$chapterName.cbz")),
        File(p.join(mangaDir.path, "$chapterName.mp4")),
        File(p.join(mangaDir.path, "$name.html")),
        File(p.join(chapterDir!.path, "$chapterName.html")),
        chapterDir,
        ...downloadLeftoversGlitch(mangaDir, chapterName), // GLITCH
      ]) {
        try {
          if (entity.existsSync()) entity.deleteSync(recursive: true);
        } catch (_) {}
      }
    }

    cancelDownloads(download.id);
  }

  void updateTrackChapterRead(dynamic ref) {
    if (!(ref is WidgetRef || ref is Ref)) return;
    if (ref is Ref && !ref.mounted) return;
    final updateProgressAfterReading = ref.read(
      updateProgressAfterReadingStateProvider,
    );
    if (!updateProgressAfterReading) return;
    final manga = this.manga.value;
    final mangaName = manga?.name;
    final chapterName = name;
    if (manga == null || manga.id == null || mangaName == null || chapterName == null) {
      return;
    }
    final chapterNumber = ChapterRecognition().parseEpisodeNumber(
      mangaName,
      chapterName,
    );

    final tracks = trackRepository.getAllByMangaIdItemType(
      manga.id!,
      manga.itemType,
    );

    for (var track in tracks) {
      final service = trackRepository.findPreferenceBySyncId(track.syncId);
      if (service == null || chapterNumber <= (track.lastChapterRead ?? 0)) {
        continue;
      }
      if (track.status == TrackStatus.completed) continue;
      final trackKey = '${track.syncId}:${track.id ?? track.mediaId}';
      if ((_inFlightTrackChapter[trackKey] ?? 0) >= chapterNumber) continue;
      _inFlightTrackChapter[trackKey] = chapterNumber;

      final isFirstRead = (track.startedReadingDate ?? 0) <= 0;
      track.lastChapterRead = chapterNumber;
      if (isFirstRead) {
        track.startedReadingDate = DateTime.now().millisecondsSinceEpoch;
      }
      if ((track.totalChapter ?? 0) > 0 &&
          track.lastChapterRead! >= track.totalChapter!) {
        track.status = TrackStatus.completed;
        track.finishedReadingDate = DateTime.now().millisecondsSinceEpoch;
      } else {
        track.status = manga.itemType != ItemType.anime
            ? TrackStatus.reading
            : TrackStatus.watching;
      }
      // Not on this ref: the reader or player it may belong to can close
      // before the tracker answers.
      ref
          .read(trackerSyncProvider.notifier)
          .update(track, manga.itemType)
          .catchError((Object e, StackTrace st) {
            recordError(e, stack: st, source: 'tracker sync');
          })
          .whenComplete(() {
            if (_inFlightTrackChapter[trackKey] == chapterNumber) {
              _inFlightTrackChapter.remove(trackKey);
            }
          });
    }
  }
}

final _inFlightTrackChapter = <String, int>{};
