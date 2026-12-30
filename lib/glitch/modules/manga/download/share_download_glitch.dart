import 'dart:io';

import 'package:mangayomi/glitch/services/cast/relay_glitch.dart';
import 'package:mangayomi/glitch/services/download_manager/downloaded_video_glitch.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/services/downloaded_chapter.dart';
import 'package:path/path.dart' as p;
import 'package:share_plus/share_plus.dart';

Future<List<File>?> sharedEpisodeGlitch(Chapter chapter, String name) async {
  if (chapter.manga.value?.itemType != ItemType.anime) return null;
  final video = await findDownloadedVideoGlitch(
    await downloadedMangaDirectories(chapter),
    name,
  );
  return [?video];
}

XFile shareFileGlitch(File file) => XFile(
  file.path,
  mimeType: switch (p.extension(file.path)) {
    '.mp4' || '.mkv' => castMimeGlitch(file.path),
    _ => null,
  },
);
