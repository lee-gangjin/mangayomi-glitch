import 'dart:io';

import 'package:path/path.dart' as p;

List<FileSystemEntity> downloadLeftoversGlitch(
  Directory series,
  String chapterName,
) {
  final video = p.join(series.path, '$chapterName.mp4');
  return [
    File(p.setExtension(video, '.mkv')),
    File('$video.complete-glitch'),
    File('$video.complete-glitch.part'),
    File('$video.part'),
    File('$video.part.meta-glitch'),
    Directory(p.join(series.path, '${chapterName}_subtitles')),
  ];
}
