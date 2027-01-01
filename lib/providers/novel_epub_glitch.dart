import 'dart:convert';

import 'package:archive/archive_io.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:html/parser.dart' as html;
import 'package:mangayomi/src/rust/api/epub.dart';
import 'package:path/path.dart' as p;

final novelEpubProviderGlitch = FutureProvider.autoDispose
    .family<EpubNovel, String>(
      (ref, path) => parseEpubFromPath(epubPath: path, fullData: true),
    );

final novelEpubChapterProviderGlitch = FutureProvider.autoDispose
    .family<EpubNovel, (String, String)>(
      (ref, key) => compute(readNovelEpubChapterGlitch, key),
    );

EpubNovel readNovelEpubChapterGlitch((String, String) key) {
  final stream = InputFileStream(key.$1);
  try {
    final archive = ZipDecoder().decodeStream(stream);
    String read(String path) {
      final file = archive.findFile(path);
      if (file == null) throw FormatException('Missing EPUB resource');
      return utf8.decode(file.content);
    }

    final container = html.parse(read('META-INF/container.xml'));
    final packagePath = container
        .querySelectorAll('*')
        .where((element) => element.localName?.split(':').last == 'rootfile')
        .firstOrNull
        ?.attributes['full-path'];
    if (packagePath == null) throw FormatException('Missing EPUB package');
    final package = html.parse(read(Uri.decodeComponent(packagePath)));
    final manifest = package
        .querySelectorAll('*')
        .where((element) => element.localName?.split(':').last == 'item');
    final item = manifest
        .where((item) => item.attributes['id'] == key.$2)
        .firstOrNull;
    final chapterPath = item == null
        ? key.$2
        : p.posix.join(p.posix.dirname(packagePath), item.attributes['href']!);
    final path = p.posix.normalize(Uri.decodeComponent(chapterPath));
    final content = read(path);
    final document = html.parse(content);
    final resources = <String>{};
    for (final element in document.querySelectorAll('img, image, source')) {
      for (final attribute in ['src', 'href', 'xlink:href']) {
        final value = element.attributes[attribute];
        if (value == null) continue;
        final uri = Uri.tryParse(value);
        if (uri == null || uri.hasScheme || uri.hasAuthority) continue;
        resources.add(
          p.posix.normalize(
            p.posix.join(p.posix.dirname(path), Uri.decodeComponent(uri.path)),
          ),
        );
      }
    }
    return EpubNovel(
      name: package.querySelector('title')?.text ?? '',
      chapters: [EpubChapter(name: '', content: content, path: key.$2)],
      images: [
        for (final path in resources)
          if (archive.findFile(path) case final file?)
            EpubResource(name: path, content: file.content),
      ],
      stylesheets: [],
    );
  } finally {
    stream.close();
  }
}
