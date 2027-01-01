import 'dart:io';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/services/upscale/npu_prepare_glitch.dart';

void main() {
  late Directory root;
  late List<int> bundle;
  final previousFetch = NpuPrepareGlitch.fetch;
  final previousRoot = NpuPrepareGlitch.root;

  setUp(() {
    root = Directory.systemTemp.createTempSync('npu_prepare_glitch');
    bundle = ZipEncoder().encode(
      Archive()..addFile(ArchiveFile.string('libQnnHtp.so', 'library')),
    );
    NpuPrepareGlitch.root = () async => Directory('${root.path}/npu');
    NpuPrepareGlitch.versions = '1.0.0-2.0.0';
    NpuPrepareGlitch.size = bundle.length;
    NpuPrepareGlitch.hash = '${sha256.convert(bundle)}';
    NpuPrepareGlitch.fetch = (uri) async => Stream.value(bundle);
  });
  tearDown(() {
    NpuPrepareGlitch.fetch = previousFetch;
    NpuPrepareGlitch.root = previousRoot;
    NpuPrepareGlitch.versions = npuVersionsGlitch;
    NpuPrepareGlitch.size = npuBundleSizeGlitch;
    NpuPrepareGlitch.hash = npuBundleHashGlitch;
    root.deleteSync(recursive: true);
  });

  List<String> entries() =>
      Directory('${root.path}/npu')
          .listSync()
          .map((entry) => entry.path.split('/').last)
          .toList();

  test('a verified bundle is extracted and becomes ready', () async {
    Uri? requested;
    NpuPrepareGlitch.fetch = (uri) async {
      requested = uri;
      return Stream.value(bundle);
    };
    final percents = <int>[];
    expect(await NpuPrepareGlitch.ready(), isNull);
    final target = await NpuPrepareGlitch.install(percents.add);
    expect(requested!.path, endsWith('/npu/${NpuPrepareGlitch.id}.zip'));
    expect(percents.last, 100);
    expect(File('$target/libQnnHtp.so').readAsStringSync(), 'library');
    expect(entries(), [NpuPrepareGlitch.id]);
    expect(await NpuPrepareGlitch.ready(), target);
    await NpuPrepareGlitch.delete();
    expect(await NpuPrepareGlitch.ready(), isNull);
  });

  test('a bundle with another hash or size is never installed', () async {
    NpuPrepareGlitch.hash = '${sha256.convert([0])}';
    await expectLater(NpuPrepareGlitch.install((_) {}), throwsFormatException);
    expect(entries(), isEmpty);
    NpuPrepareGlitch.hash = '${sha256.convert(bundle)}';
    NpuPrepareGlitch.size = bundle.length - 1;
    await expectLater(NpuPrepareGlitch.install((_) {}), throwsFormatException);
    expect(entries(), isEmpty);
    expect(await NpuPrepareGlitch.ready(), isNull);
  });

  test('an interrupted download leaves nothing behind', () async {
    NpuPrepareGlitch.fetch = (uri) async => Stream.fromFutures([
      Future.value(bundle.sublist(0, 8)),
      Future<List<int>>.error(const SocketException('closed')),
    ]);
    await expectLater(
      NpuPrepareGlitch.install((_) {}),
      throwsA(isA<SocketException>()),
    );
    expect(entries(), isEmpty);
  });

  test('another ORT or QNN version releases the prepared files', () async {
    final target = await NpuPrepareGlitch.install((_) {});
    Directory('$target/cache').createSync();
    File('${root.path}/npu/stale.zip').writeAsStringSync('partial');
    NpuPrepareGlitch.versions = '1.0.1-2.0.0';
    expect(await NpuPrepareGlitch.ready(), isNull);
    expect(entries(), isEmpty);
  });

  test('the pinned bundle follows the ONNX Runtime version of the build', () {
    final gradle = File('android/app/glitch.gradle').readAsStringSync();
    expect(
      gradle,
      contains(
        'onnxruntime-android-qnn:${npuVersionsGlitch.split('-').first}"',
      ),
    );
    expect(gradle, contains('"**/libQnn*.so", "**/libonnxruntime.so"'));
    expect(RegExp(r'^[0-9a-f]{64}$').hasMatch(npuBundleHashGlitch), isTrue);
    expect(npuBundleSizeGlitch, greaterThan(0));
    expect(gpuVersionsGlitch, '${npuVersionsGlitch.split('-').first}-webgpu');
    expect(RegExp(r'^[0-9a-f]{64}$').hasMatch(gpuBundleHashGlitch), isTrue);
    expect(gpuBundleSizeGlitch, greaterThan(0));
  });
}
