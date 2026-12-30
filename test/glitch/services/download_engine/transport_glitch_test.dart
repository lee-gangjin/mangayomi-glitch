import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/io_client.dart';
import 'package:mangayomi/glitch/services/download_engine/fetch_glitch.dart';
import 'package:mangayomi/glitch/models/download_job_glitch.dart';
import 'package:mangayomi/glitch/services/download_engine/transport_glitch.dart';
import 'package:mangayomi/glitch/services/download_manager/download_receipt_glitch.dart';
import 'package:mangayomi/glitch/modules/manga/download/share_download_glitch.dart';
import 'package:mangayomi/glitch/services/download_manager/downloaded_video_glitch.dart';
import 'package:mangayomi/models/page.dart';

void main() {
  late HttpServer server;
  late Directory directory;
  late IOClient client;
  late Map<String, int> hits;
  final png = Uint8List.fromList([
    0x89,
    0x50,
    0x4e,
    0x47,
    0x0d,
    0x0a,
    0x1a,
    0x0a,
    ...List.filled(64, 7),
  ]);
  final jpeg = Uint8List.fromList([
    0xff,
    0xd8,
    0xff,
    0xe0,
    ...List.filled(64, 9),
  ]);
  const transport = DartDownloadTransportGlitch(workers: 2);

  DownloadFetchGlitch fetch() => DownloadFetchGlitch(
    client,
    cancelled: () => false,
    onCancel: (_) => () {},
    pause: (_, {retryAfter}) => Duration.zero,
  );

  List<PageUrl> pages(List<String> paths) => [
    for (var i = 0; i < paths.length; i++)
      PageUrl(
        'http://127.0.0.1:${server.port}${paths[i]}',
        fileName: '${directory.path}/chapter/${'$i'.padLeft(3, '0')}',
      ),
  ];

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('transport-glitch-');
    client = IOClient(HttpClient());
    hits = {};
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      final path = request.uri.path;
      hits[path] = (hits[path] ?? 0) + 1;
      if (path.startsWith('/png')) {
        request.response.add(png);
      } else if (path.startsWith('/jpg')) {
        request.response.add(jpeg);
      } else if (path == '/video') {
        request.response.add(List.filled(5000, 1));
      } else {
        request.response.write('<html>blocked</html>');
      }
      await request.response.close();
    });
  });

  tearDown(() async {
    client.close();
    await server.close(force: true);
    await directory.delete(recursive: true);
  });

  test('a text page is saved locally beside the remote comic', () async {
    final list = pages(['/png1', '/unused']);
    list.last.url = 'http://tachiyomi-lib-textinterceptor/Title/Caption';
    final job = DownloadTransferGlitch(kind: 'images', files: list);
    await transport.transfer(job, fetch(), (_) {});
    expect(hits, {'/png1': 1});
    expect(verifiedDownloadImageGlitch(list.last)?.path, endsWith('001.png'));
    await transport.transfer(job, fetch(), (_) {});
    expect(hits, {'/png1': 1});
  });

  test('pages land under their detected type with a receipt', () async {
    final seen = <double>[];
    await transport.transfer(
      DownloadTransferGlitch(kind: 'images', files: pages(['/png1', '/jpg1'])),
      fetch(),
      seen.add,
    );
    final names = Directory(
      '${directory.path}/chapter',
    ).listSync().map((e) => e.uri.pathSegments.last).toList()..sort();
    expect(names, [
      '000.complete-glitch',
      '000.png',
      '001.complete-glitch',
      '001.jpg',
    ]);
    expect(seen.last, 1);
  });

  test('only pages without a matching receipt are fetched again', () async {
    await transport.transfer(
      DownloadTransferGlitch(kind: 'images', files: pages(['/png1', '/png2'])),
      fetch(),
      (_) {},
    );
    File('${directory.path}/chapter/001.png').writeAsBytesSync([1, 2, 3]);
    hits.clear();
    await transport.transfer(
      DownloadTransferGlitch(kind: 'images', files: pages(['/png1', '/png2'])),
      fetch(),
      (_) {},
    );
    expect(hits, {'/png2': 1});
    hits.clear();
    await transport.transfer(
      DownloadTransferGlitch(kind: 'images', files: pages(['/png1', '/jpg9'])),
      fetch(),
      (_) {},
    );
    expect(hits, {'/jpg9': 1});
    expect(File('${directory.path}/chapter/001.png').existsSync(), false);
    expect(File('${directory.path}/chapter/001.jpg').existsSync(), true);
  });

  test(
    'a receipt selects the published extension even with a stale sibling',
    () async {
      final page = pages(['/png1']).single;
      final image = await storeDownloadedPageGlitch(page, png);
      final old = File('${page.fileName}.jpg')
        ..writeAsBytesSync(List.filled(png.length, 1));
      expect(verifiedDownloadImageGlitch(page)?.path, image.path);
      expect(verifiedDownloadFile(page, old), isFalse);
      image.deleteSync();
      expect(verifiedDownloadImageGlitch(page), isNull);
      await writeDownloadReceipt(page, old);
      expect(verifiedDownloadImageGlitch(page)?.path, old.path);
      File('${page.fileName}.complete-glitch').writeAsStringSync(
        jsonEncode({
          'url': page.url,
          'size': png.length,
          'extension': '../bad',
        }),
      );
      expect(verifiedDownloadImageGlitch(page), isNull);
    },
  );

  test('a page that is not an image asks for a fresh plan', () async {
    await expectLater(
      transport.transfer(
        DownloadTransferGlitch(
          kind: 'images',
          files: pages(['/png1', '/html']),
        ),
        fetch(),
        (_) {},
      ),
      throwsA(
        isA<DownloadRetryGlitch>().having((e) => e.refresh, 'refresh', true),
      ),
    );
    expect(File('${directory.path}/chapter/001.html').existsSync(), false);
  });

  test('a native file receipt can have an empty extension', () async {
    final file = File('${directory.path}/episode.mp4')..writeAsBytesSync([1]);
    final page = PageUrl('https://h/video', fileName: file.path);
    await writeDownloadReceipt(page, file, extension: '');
    expect(verifiedDownloadFile(page, file), isTrue);
    expect(verifiedDownloadImageGlitch(page), isNull);
  });

  test(
    'a video challenge cannot replace an existing file or earn a receipt',
    () async {
      final page = pages(['/html']).single;
      final output = File(page.fileName!);
      await output.parent.create(recursive: true);
      await output.writeAsBytes([1, 2, 3, 4]);
      await expectLater(
        transport.transfer(
          DownloadTransferGlitch(kind: 'video', files: [page]),
          fetch(),
          (_) {},
        ),
        throwsA(
          isA<DownloadRetryGlitch>().having((e) => e.refresh, 'refresh', true),
        ),
      );
      expect(output.readAsBytesSync(), [1, 2, 3, 4]);
      expect(verifiedDownloadFile(page, output), isFalse);
      expect(File('${output.path}.part').existsSync(), isFalse);
      expect(hits['/html'], 1);
    },
  );

  test(
    'restart, legacy folders, replacement and sharing use one episode',
    () async {
      final old = Directory('${directory.path}/legacy')..createSync();
      final legacy = File('${old.path}/E.1.mp4')..writeAsStringSync('legacy');
      File? find() => downloadedVideoGlitch([directory, old], 'E.1');
      expect(find()?.path, legacy.path);
      expect(
        (await findDownloadedVideoGlitch([directory, old], 'E.1'))?.path,
        legacy.path,
      );
      final mp4 = File('${directory.path}/E.1.mp4')
        ..writeAsStringSync('silent');
      final page = PageUrl('https://media.example/episode', fileName: mp4.path);
      await writeDownloadReceipt(page, mp4);
      expect(verifiedDownloadVideoGlitch(page), isTrue);
      final mkv = File('${directory.path}/E.1.mkv');
      final staged = File('${directory.path}/mux.part')
        ..writeAsStringSync('stereo');
      publishVideoGlitch(staged, mkv);
      expect(verifiedDownloadVideoGlitch(page), isFalse);
      await writeDownloadReceipt(page, mkv, extension: '.mkv');
      expect(verifiedDownloadVideoGlitch(page), isTrue);
      expect(find()?.path, mkv.path);
      expect(
        (await findDownloadedVideoGlitch([directory, old], 'E.1'))?.path,
        mkv.path,
      );
      expect(shareFileGlitch(find()!).mimeType, 'video/x-matroska');
      expect(mp4.existsSync(), isFalse);
      expect(legacy.readAsStringSync(), 'legacy');
      expect(
        () => publishVideoGlitch(staged, mp4),
        throwsA(isA<FileSystemException>()),
      );
      expect(mkv.readAsStringSync(), 'stereo');
      mkv.writeAsStringSync('short');
      expect(verifiedDownloadVideoGlitch(page), isFalse);
      final direct = PageUrl(
        'http://127.0.0.1:${server.port}/video',
        fileName: mp4.path,
      );
      await transport.transfer(
        DownloadTransferGlitch(kind: 'video', files: [direct]),
        fetch(),
        (_) {},
      );
      expect(mkv.existsSync(), isFalse);
      expect(find()?.path, mp4.path);
      expect(shareFileGlitch(find()!).mimeType, 'video/mp4');
      expect(verifiedDownloadVideoGlitch(direct), isTrue);
      expect(verifiedDownloadVideoGlitch(page), isFalse);
    },
  );

  test('a finished video is kept and not fetched twice', () async {
    final page = PageUrl(
      'http://127.0.0.1:${server.port}/video',
      fileName: '${directory.path}/e.mp4',
    );
    final transfer = DownloadTransferGlitch(kind: 'video', files: [page]);
    await transport.transfer(transfer, fetch(), (_) {});
    await transport.transfer(transfer, fetch(), (_) {});
    expect(File(page.fileName!).lengthSync(), 5000);
    expect(hits, {'/video': 1});
  });
}
