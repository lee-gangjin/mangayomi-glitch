part of '../../../../../modules/manga/download/providers/convert_to_cbz.dart';

List<String> writeCbzGlitch(
  String chapterDir,
  String cbzPath,
  List<String> images,
  int expectedPages, {
  String? comicInfo,
}) {
  if (images.length != expectedPages ||
      images.any((p) => !File(p).existsSync())) {
    throw FileSystemException('Chapter pages are incomplete', chapterDir);
  }
  if (images.isEmpty) return images;
  final temporary = File('$cbzPath.glitch-part');
  final output = OutputFileStream(temporary.path);
  var closed = false;
  try {
    final encoder = ZipEncoder()..startEncode(output);
    for (final image in images) {
      final input = InputFileStream(image);
      try {
        encoder.add(
          ArchiveFile.stream(path.basename(image), input)
            ..compression = CompressionType.none,
        );
      } finally {
        input.closeSync();
      }
    }
    if (comicInfo != null) {
      encoder.add(ArchiveFile.bytes('ComicInfo.xml', utf8.encode(comicInfo)));
    }
    encoder.endEncode();
    output.closeSync();
    closed = true;
    final file = temporary.openSync(mode: FileMode.append);
    try {
      file.flushSync();
    } finally {
      file.closeSync();
    }
    temporary.renameSync(cbzPath);
    Directory(chapterDir).deleteSync(recursive: true);
    return images;
  } finally {
    if (!closed) output.closeSync();
    if (temporary.existsSync()) temporary.deleteSync();
  }
}
