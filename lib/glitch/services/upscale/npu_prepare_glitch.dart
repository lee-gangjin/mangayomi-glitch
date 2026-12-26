import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:archive/archive_io.dart';
import 'package:crypto/crypto.dart';
import 'package:mangayomi/glitch/services/http/download_stream_glitch.dart';
import 'package:path_provider/path_provider.dart';

const npuVersionsGlitch = '1.29.0-2.42.0';
const npuBundleSizeGlitch = 74615820;
const npuBundleHashGlitch =
    'aca51991ec1ee5766d2493341e06ea7243ca50dfbc7211653e92ac01433f77fc';
const gpuVersionsGlitch = '1.29.0-webgpu';
const gpuBundleSizeGlitch = 12122587;
const gpuBundleHashGlitch =
    '13109939cdb6c40d57ec396553f5c599af8e1232a31f9a4e0fa924c5ec66200e';

class NpuPrepareGlitch {
  NpuPrepareGlitch._();

  static const _base =
      'https://github.com/lee-gangjin/mangayomi-glitch/releases/download/toonviewer-models';
  static String versions = npuVersionsGlitch;
  static int size = npuBundleSizeGlitch;
  static String hash = npuBundleHashGlitch;
  static String get id => '$versions-${hash.substring(0, 12)}';

  static Future<Directory> Function() root = () async => Directory(
    '${(await getApplicationSupportDirectory()).parent.path}/no_backup/glitch_npu',
  );

  static Future<Stream<List<int>>> Function(Uri uri) fetch = (uri) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 20);
    try {
      final response = await (await client.getUrl(uri)).close();
      client.close();
      if (response.statusCode != 200) {
        await response.drain<void>().timeout(const Duration(seconds: 10));
        throw HttpException('${response.statusCode}', uri: uri);
      }
      return response.timeout(const Duration(seconds: 30));
    } catch (_) {
      client.close(force: true);
      rethrow;
    }
  };

  static Future<String?> ready() async {
    final directory = await root();
    if (!await directory.exists()) return null;
    String? found;
    await for (final entry in directory.list()) {
      if (entry is Directory && entry.path.endsWith('/$id')) {
        found = entry.path;
      } else {
        try {
          await entry.delete(recursive: true);
          // ignore: empty_catches
        } on FileSystemException {}
      }
    }
    return found;
  }

  static Future<String> install(void Function(int percent) progress) async {
    final directory = await (await root()).create(recursive: true);
    final target = '${directory.path}/$id';
    final archive = File('$target.zip');
    final work = Directory('$target.part');
    try {
      final done = Completer<void>();
      final subscription = downloadToFileGlitch(
        await fetch(Uri.parse('$_base/$id.zip')),
        archive,
        onProgress: (received) {
          if (received > size && !done.isCompleted) {
            done.completeError(const FormatException('size'));
          }
          progress(received * 100 ~/ size);
        },
        onError: (error, stack) {
          if (!done.isCompleted) done.completeError(error, stack);
        },
        onWriteFailed: (error, stack) {
          if (!done.isCompleted) done.completeError(error, stack);
        },
        onDone: () async {
          if (!done.isCompleted) done.complete();
        },
      );
      try {
        await done.future;
      } finally {
        await subscription.cancel();
      }
      if (await archive.length() != size ||
          '${await sha256.bind(archive.openRead()).first}' != hash) {
        throw const FormatException('integrity');
      }
      if (await work.exists()) await work.delete(recursive: true);
      await _extract(archive.path, work.path);
      await work.rename(target);
      return target;
    } finally {
      for (final FileSystemEntity entry in [archive, work]) {
        try {
          await entry.delete(recursive: true);
          // ignore: empty_catches
        } on FileSystemException {}
      }
    }
  }

  static Future<void> _extract(String from, String to) =>
      Isolate.run(() => extractFileToDisk(from, to));

  static Future<void> delete() async {
    final directory = await root();
    if (await directory.exists()) await directory.delete(recursive: true);
  }
}
