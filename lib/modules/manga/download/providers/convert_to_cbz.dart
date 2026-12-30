import 'package:mangayomi/glitch/services/download_manager/download_receipt_glitch.dart'; // GLITCH
import 'dart:convert';
import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:flutter/foundation.dart';
import 'package:mangayomi/utils/downloaded_page_file.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:path/path.dart' as path;
part 'convert_to_cbz.g.dart';

/// Metadata for ComicInfo.xml generation (serializable for isolate).
class ComicInfoData {
  final String? title;
  final String? series;
  final String? number;
  final String? writer;
  final String? penciller;
  final String? summary;
  final String? genre;
  final String? translator;
  final String? publishingStatusStr;
  final int pageCount;

  const ComicInfoData({
    this.title,
    this.series,
    this.number,
    this.writer,
    this.penciller,
    this.summary,
    this.genre,
    this.translator,
    this.publishingStatusStr,
    this.pageCount = 0,
  });
}

@riverpod
Future<List<String>> convertToCBZ(
  Ref ref,
  String chapterDir,
  String mangaDir,
  String chapterName,
  List<String> pageList, {
  ComicInfoData? comicInfo,
}) async {
  return compute(_convertToCBZ, (
    chapterDir,
    mangaDir,
    chapterName,
    pageList,
    comicInfo,
  ));
}

String _buildComicInfoXml(ComicInfoData info, int pageCount) {
  final sb = StringBuffer();
  sb.writeln('<?xml version="1.0" encoding="utf-8"?>');
  sb.writeln(
    '<ComicInfo xmlns:xsd="http://www.w3.org/2001/XMLSchema" '
    'xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance">',
  );

  void addTag(String tag, String? value) {
    if (value != null && value.isNotEmpty) {
      final escaped = _xmlEscape(value);
      sb.writeln('  <$tag>$escaped</$tag>');
    }
  }

  addTag('Title', info.title);
  addTag('Series', info.series);
  addTag('Number', info.number);
  addTag('Writer', info.writer);
  addTag('Penciller', info.penciller);
  addTag('Summary', info.summary);
  addTag('Genre', info.genre);
  addTag('Translator', info.translator);
  if (pageCount > 0) {
    sb.writeln('  <PageCount>$pageCount</PageCount>');
  }
  addTag('PublishingStatusTachiyomi', info.publishingStatusStr);

  sb.writeln('</ComicInfo>');
  return sb.toString();
}

String _xmlEscape(String value) {
  return value
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;')
      .replaceAll("'", '&apos;');
}

List<String> _convertToCBZ(
  (String, String, String, List<String>, ComicInfoData?) datas,
) {
  final (chapterDir, mangaDir, chapterName, pageList, comicInfo) = datas;
  final chapterDirectory = Directory(chapterDir);
  final imagesPaths = <String>[];
  for (var index = 0; index < pageList.length; index++) {
    final file = findDownloadedPageFile(chapterDirectory, index);
    if (file != null) imagesPaths.add(archiveDownloadImageGlitch(file).path); // GLITCH
  }
  imagesPaths.sort();

  return writeCbzGlitch(chapterDir, path.join(mangaDir, "$chapterName.cbz"), imagesPaths, pageList.length, comicInfo: comicInfo == null ? null : _buildComicInfoXml(comicInfo, imagesPaths.length)); // GLITCH
}

// GLITCH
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
