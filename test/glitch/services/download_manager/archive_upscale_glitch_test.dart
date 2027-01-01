import 'dart:convert';
import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:mangayomi/services/download_manager/archive_upscale_glitch.dart';
import 'package:mangayomi/services/download_manager/upscaled_image_glitch.dart';
import 'package:mangayomi/services/upscale/remote_upscale_glitch.dart';

void main() {
  late Directory root;
  late File original;
  late List<int> originalBytes;
  late List<int> resultBytes;
  late HttpServer server;
  var deletes = 0;
  var submits = 0;
  var cancelled = false;
  var state = 'complete';
  var badResult = false;
  var supportsArchive = true;
  const id = '0123456789abcdef0123456789abcdef';

  List<int> zip(Map<String, List<int>> files) {
    final archive = Archive();
    for (final file in files.entries) {
      archive.add(
        ArchiveFile.bytes(file.key, file.value)
          ..compression = CompressionType.none,
      );
    }
    return ZipEncoder().encode(archive);
  }

  setUp(() async {
    root = await Directory.systemTemp.createTemp('archive-upscale');
    final png = img.encodePng(img.Image(width: 4, height: 6));
    final input = File('${root.path}/page.png')..writeAsBytesSync(png);
    final marked = File('${root.path}/marked.png');
    await writeUpscaledImageGlitch(input.path, marked.path);
    originalBytes = zip({
      '000.png': png,
      'ComicInfo.xml': utf8.encode('<ComicInfo/>'),
    });
    original = File('${root.path}/chapter.cbz')
      ..writeAsBytesSync(originalBytes);
    resultBytes = zip({
      '000.png': marked.readAsBytesSync(),
      'ComicInfo.xml': utf8.encode('<ComicInfo/>'),
      archiveManifestGlitch: utf8.encode(
        jsonEncode({
          'version': 1,
          'mode': 'realcugan',
          'pages': [
            {'source': '000.png', 'output': '000.png', 'width': 4, 'height': 6},
          ],
        }),
      ),
    });
    deletes = 0;
    submits = 0;
    cancelled = false;
    state = 'complete';
    badResult = false;
    supportsArchive = true;
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      expect(
        request.headers.value(HttpHeaders.authorizationHeader),
        'Bearer test',
      );
      if (request.method == 'POST') {
        submits++;
        final uploaded = await request.fold<List<int>>(
          [],
          (a, b) => a..addAll(b),
        );
        expect(uploaded, originalBytes);
        expect(request.uri.queryParameters['mode'], 'realcugan');
        request.response.statusCode = 202;
        request.response.write(jsonEncode({'id': id}));
      } else if (request.uri.path.endsWith('/health')) {
        request.response.write(jsonEncode({'cbz_upscale': supportsArchive}));
      } else if (request.method == 'DELETE') {
        deletes++;
        request.response.statusCode = 204;
      } else if (request.uri.path.endsWith('/result')) {
        request.response.add(badResult ? originalBytes : resultBytes);
      } else {
        request.response.write(
          jsonEncode({
            'state': state,
            'completed': 0,
            'total': 1,
            'error': 'GPU failed',
          }),
        );
      }
      await request.response.close();
    });
  });
  tearDown(() async {
    await server.close(force: true);
    await root.delete(recursive: true);
  });

  Future<void> run({void Function(String)? onStage}) => upscaleArchiveGlitch(
    archive: original,
    config: RemoteUpscaleConfigGlitch(
      enabled: true,
      url: 'http://127.0.0.1:${server.port}',
      token: 'test',
      format: 'png',
    ),
    mode: 3,
    cancelled: () => cancelled,
    onProgress: (_, _) async {},
    onStage: onStage ?? (_) {},
    pollInterval: const Duration(milliseconds: 10),
  );

  test('older Assistant is rejected before uploading the CBZ', () async {
    supportsArchive = false;
    await expectLater(run(), throwsStateError);
    expect(submits, 0);
    expect(original.readAsBytesSync(), originalBytes);
  });

  test('replaces verified CBZ and skips an already upscaled archive', () async {
    final stages = <String>[];
    await run(onStage: stages.add);
    expect(original.readAsBytesSync(), resultBytes);
    expect(archiveAlreadyUpscaledGlitch(original.path), isTrue);
    expect(stages, ['upload', 'replace']);
    expect(deletes, 1);
    await run();
    expect(submits, 1);
    expect(File('${original.path}.upscale-part').existsSync(), isFalse);
  });
  test('backend failure preserves original and cleans up remote job', () async {
    state = 'failed';
    await expectLater(run(), throwsStateError);
    expect(original.readAsBytesSync(), originalBytes);
    expect(deletes, 1);
  });
  test('invalid result is never published', () async {
    badResult = true;
    await expectLater(run(), throwsFormatException);
    expect(original.readAsBytesSync(), originalBytes);
    expect(File('${original.path}.upscale-part').existsSync(), isFalse);
    expect(deletes, 1);
  });
  test('cancellation during processing leaves readable original', () async {
    state = 'processing';
    await expectLater(
      run(
        onStage: (stage) {
          if (stage == 'processing') cancelled = true;
        },
      ),
      throwsStateError,
    );
    expect(original.readAsBytesSync(), originalBytes);
    expect(deletes, 1);
  });
  test('metadata and page mapping are checked before replacement', () {
    final output = ZipDecoder().decodeBytes(resultBytes);
    output.add(ArchiveFile.bytes('ComicInfo.xml', utf8.encode('changed')));
    final result = File('${root.path}/bad.cbz')
      ..writeAsBytesSync(ZipEncoder().encode(output));
    expect(
      () => validateUpscaledArchiveGlitch(
        original.path,
        result.path,
        'realcugan',
      ),
      throwsFormatException,
    );
    result.writeAsBytesSync(resultBytes);
    expect(
      () => validateUpscaledArchiveGlitch(original.path, result.path, 'janai'),
      throwsFormatException,
    );
    final corrupt = List<int>.from(resultBytes);
    corrupt[40] ^= 255;
    result.writeAsBytesSync(corrupt);
    expect(
      () => validateUpscaledArchiveGlitch(
        original.path,
        result.path,
        'realcugan',
      ),
      throwsA(anything),
    );
  });
}
