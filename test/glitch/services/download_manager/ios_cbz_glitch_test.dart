import 'dart:convert';
import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/utils/reg_exp_matcher.dart';
import 'package:mangayomi/modules/manga/download/providers/convert_to_cbz.dart';

void main() {
  late Directory root, chapter;
  setUp(() {
    root = Directory.systemTemp.createTempSync('ios-cbz');
    chapter = Directory('${root.path}/chapter')..createSync();
  });
  tearDown(() => root.deleteSync(recursive: true));

  test('streams many images into a complete CBZ with metadata', () {
    final images = List.generate(300, (i) {
      final file = File('${chapter.path}/${i.toString().padLeft(4, '0')}.png');
      file.writeAsBytesSync(List.filled(8192, i % 256));
      return file.path;
    });
    final target = '${root.path}/chapter.cbz';
    writeCbzGlitch(
      chapter.path,
      target,
      images,
      300,
      comicInfo: '<ComicInfo><PageCount>300</PageCount></ComicInfo>',
    );
    final input = InputFileStream(target);
    try {
      final archive = ZipDecoder().decodeStream(input, verify: true);
      expect(archive.length, 301);
      expect(archive.findFile('0299.png')!.readBytes()!, List.filled(8192, 43));
      expect(archive.findFile('ComicInfo.xml'), isNotNull);
    } finally {
      input.closeSync();
    }
    expect(chapter.existsSync(), false);
    expect(File('$target.glitch-part').existsSync(), false);
  });

  test('public conversion uses ZIP STORE on the current platform', () async {
    final name = '${padIndex(0)}.png';
    File('${chapter.path}/$name').writeAsBytesSync(List.filled(65536, 42));
    final container = ProviderContainer();
    addTearDown(container.dispose);
    await container.read(
      convertToCBZProvider(chapter.path, root.path, 'public', [
        'placeholder.jpg',
      ]).future,
    );
    final input = InputFileStream('${root.path}/public.cbz');
    try {
      final archive = ZipDecoder().decodeStream(input, verify: true);
      expect(archive.findFile(name)!.compression, CompressionType.none);
      expect(archive.findFile(name)!.readBytes()!, List.filled(65536, 42));
    } finally {
      input.closeSync();
    }
  });

  test(
    'conversion archives the receipted image over a stale sibling',
    () async {
      final base = '${chapter.path}/${padIndex(0)}';
      File('$base.jpg').writeAsStringSync('old');
      File('$base.png').writeAsStringSync('new');
      File('$base.complete-glitch').writeAsStringSync(
        jsonEncode({'url': 'https://h/0', 'extension': '.png', 'size': 3}),
      );
      final container = ProviderContainer();
      addTearDown(container.dispose);
      await container.read(
        convertToCBZProvider(chapter.path, root.path, 'chapter', [base]).future,
      );
      final archive = ZipDecoder().decodeBytes(
        File('${root.path}/chapter.cbz').readAsBytesSync(),
      );
      expect(archive.single.name, '${padIndex(0)}.png');
      expect(archive.single.readBytes(), utf8.encode('new'));
    },
  );

  test('missing pages preserve both originals and an existing archive', () {
    final page = File('${chapter.path}/0000.png')
      ..writeAsStringSync('original');
    final target = File('${root.path}/chapter.cbz')
      ..writeAsStringSync('previous');
    expect(
      () => writeCbzGlitch(chapter.path, target.path, [page.path], 2),
      throwsA(isA<FileSystemException>()),
    );
    expect(page.readAsStringSync(), 'original');
    expect(target.readAsStringSync(), 'previous');
  });

  test(
    'publication failure leaves images and removes the temporary archive',
    () {
      final page = File('${chapter.path}/0000.png')
        ..writeAsStringSync('original');
      final target = Directory('${root.path}/blocked.cbz')..createSync();
      expect(
        () => writeCbzGlitch(chapter.path, target.path, [page.path], 1),
        throwsA(isA<FileSystemException>()),
      );
      expect(page.readAsStringSync(), 'original');
      expect(target.existsSync(), true);
      expect(File('${target.path}.glitch-part').existsSync(), false);
    },
  );
}
