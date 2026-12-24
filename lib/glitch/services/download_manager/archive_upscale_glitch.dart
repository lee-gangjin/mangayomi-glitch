import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:flutter/foundation.dart';
import 'package:mangayomi/glitch/services/upscale/janai_auto_glitch.dart';
import 'package:mangayomi/glitch/services/upscale/remote_upscale_glitch.dart';
import 'package:mangayomi/utils/downloaded_page_file.dart';
import 'package:path/path.dart' as p;

import 'upscaled_image_glitch.dart';

const archiveManifestGlitch = 'GlitchUpscale.json';
final archiveUpscaleStagesGlitch = ValueNotifier<Map<int, String>>({});
Future<void> _archiveQueue = Future.value();

Future<void> queueArchiveUpscaleGlitch({
  required int id,
  required File archive,
  required RemoteUpscaleConfigGlitch config,
  required int mode,
  required bool Function() cancelled,
  required Future<void> Function(int, int) onProgress,
}) async {
  void stage(String value) {
    archiveUpscaleStagesGlitch.value = {
      ...archiveUpscaleStagesGlitch.value,
      id: value,
    };
  }

  stage('queued');
  final previous = _archiveQueue;
  final finished = Completer<void>();
  _archiveQueue = finished.future;
  try {
    var waiting = true;
    unawaited(previous.then((_) => waiting = false));
    while (waiting) {
      if (cancelled()) throw StateError('Download cancelled');
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
    if (cancelled()) throw StateError('Download cancelled');
    await upscaleArchiveGlitch(
      archive: archive,
      config: config,
      mode: mode,
      cancelled: cancelled,
      onProgress: onProgress,
      onStage: stage,
    );
  } finally {
    archiveUpscaleStagesGlitch.value = {...archiveUpscaleStagesGlitch.value}
      ..remove(id);
    unawaited(previous.whenComplete(finished.complete));
  }
}

Future<void> upscaleArchiveGlitch({
  required File archive,
  required RemoteUpscaleConfigGlitch config,
  required int mode,
  required bool Function() cancelled,
  required Future<void> Function(int, int) onProgress,
  required void Function(String) onStage,
  Duration pollInterval = const Duration(seconds: 1),
}) async {
  final originalPath = archive.path;
  if (await compute(archiveAlreadyUpscaledGlitch, originalPath)) {
    return;
  }
  if (!config.active) throw StateError('Glitch Assistant is not configured');
  final name = remoteUpscaleModeNameGlitch(mode);
  if (name == null) throw StateError('Unsupported archive upscale mode');
  if (await archive.length() > 1 << 30) throw StateError('CBZ exceeds 1 GiB');
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
  final result = File('$originalPath.upscale-part');
  String? job;
  final deadline = DateTime.now().add(const Duration(hours: 8));
  void check() {
    if (cancelled()) throw StateError('Download cancelled');
    if (DateTime.now().isAfter(deadline)) {
      throw TimeoutException('Archive upscale timed out');
    }
  }

  final timer = Timer.periodic(const Duration(milliseconds: 200), (_) {
    if (cancelled() || DateTime.now().isAfter(deadline)) {
      client.close(force: true);
    }
  });
  Future<HttpClientResponse> request(
    String method,
    String path, {
    File? body,
  }) async {
    check();
    final req = await client.openUrl(
      method,
      remoteUpscaleEndpointGlitch(config.url, path),
    );
    if (config.token.isNotEmpty) {
      req.headers.set(
        HttpHeaders.authorizationHeader,
        'Bearer ${config.token}',
      );
    }
    if (body != null) {
      req.headers.contentType = ContentType('application', 'vnd.comicbook+zip');
      req.contentLength = await body.length();
      await req.addStream(body.openRead()).timeout(const Duration(minutes: 10));
    }
    final response = await req.close().timeout(const Duration(minutes: 2));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      await response.drain<void>().timeout(const Duration(seconds: 30));
      if (response.statusCode == 404 && job == null) {
        throw StateError('Update Glitch Assistant to use CBZ upscaling');
      }
      throw HttpException('Glitch Assistant HTTP ${response.statusCode}');
    }
    return response;
  }

  Future<Map<String, dynamic>> json(HttpClientResponse response) async {
    final data = <int>[];
    await for (final chunk in response.timeout(const Duration(seconds: 30))) {
      if (data.length + chunk.length > 1 << 20) {
        throw const FormatException('Oversized job response');
      }
      data.addAll(chunk);
    }
    return jsonDecode(utf8.decode(data)) as Map<String, dynamic>;
  }

  try {
    final health = await json(await request('GET', 'v1/health'));
    if (health['cbz_upscale'] != true) {
      throw StateError('Update Glitch Assistant to use CBZ upscaling');
    }
    onStage('upload');
    final query = Uri(
      queryParameters: {
        'mode': name,
        'format': config.format,
        'quality': '${remoteUpscaleQualityForGlitch(config.format)}',
        if (name == 'janai') 'model_revision': janaiRevisionGlitch,
      },
    ).query;
    final submitted = await json(
      await request('POST', 'v1/upscale/cbz?$query', body: archive),
    );
    job = submitted['id'] as String;
    if (!RegExp(r'^[a-f0-9]{32}$').hasMatch(job)) {
      throw const FormatException('Invalid archive job');
    }
    while (true) {
      check();
      final status = await json(await request('GET', 'v1/upscale/cbz/$job'));
      final state = status['state'];
      if (state == 'failed') {
        throw StateError('Glitch Assistant: ${status['error']}');
      }
      if (state == 'complete') break;
      if (state != 'queued' && state != 'processing') {
        throw const FormatException('Invalid job state');
      }
      onStage('processing');
      final completed = status['completed'] as int;
      final total = status['total'] as int;
      if (total <= 0 || completed < 0 || completed > total) {
        throw const FormatException('Invalid job progress');
      }
      await onProgress(completed, total);
      await Future<void>.delayed(pollInterval);
    }
    onStage('replace');
    final response = await request('GET', 'v1/upscale/cbz/$job/result');
    final sink = result.openWrite();
    var bytes = 0;
    try {
      await sink.addStream(
        response.timeout(const Duration(minutes: 2)).map((chunk) {
          check();
          bytes += chunk.length;
          if (bytes > 2 << 30) {
            throw const FormatException('CBZ result exceeds 2 GiB');
          }
          return chunk;
        }),
      );
      await sink.flush();
    } finally {
      await sink.close();
    }
    final resultPath = result.path;
    await compute(_validateResult, (originalPath, resultPath, name));
    check();
    final handle = await result.open(mode: FileMode.append);
    try {
      await handle.flush();
    } finally {
      await handle.close();
    }
    check();
    await result.rename(originalPath);
  } finally {
    timer.cancel();
    client.close(force: true);
    if (await result.exists()) await result.delete();
    if (job != null && RegExp(r'^[a-f0-9]{32}$').hasMatch(job)) {
      final cleanup = HttpClient()
        ..connectionTimeout = const Duration(seconds: 5);
      try {
        await (() async {
          final req = await cleanup.deleteUrl(
            remoteUpscaleEndpointGlitch(config.url, 'v1/upscale/cbz/$job'),
          );
          if (config.token.isNotEmpty) {
            req.headers.set(
              HttpHeaders.authorizationHeader,
              'Bearer ${config.token}',
            );
          }
          await (await req.close()).drain<void>();
        })().timeout(const Duration(seconds: 5));
      } catch (_) {
      } finally {
        cleanup.close(force: true);
      }
    }
  }
}

Archive _open(InputFileStream stream, {bool stored = false}) {
  final directory = ZipDirectory()..read(stream);
  if (directory.fileHeaders.length > 2002 ||
      directory.fileHeaders.any(
        (h) => ((h.externalFileAttributes >> 16) & 0xf000) == 0xa000,
      )) {
    throw const FormatException('Unsafe CBZ entries');
  }
  stream.setPosition(0);
  final decoder = ZipDecoder();
  final archive = decoder.decodeStream(stream);
  if (archive.length > 2002 ||
      decoder.directory.fileHeaders.length != archive.length) {
    throw const FormatException('Invalid CBZ entries');
  }
  final names = <String>{};
  var total = 0;
  for (final file in archive) {
    total += file.size;
    if (!file.isFile ||
        file.isSymbolicLink ||
        (stored && file.compression != CompressionType.none) ||
        file.name.contains(RegExp(r'[/\\\x00]')) ||
        file.name.isEmpty ||
        file.name == '.' ||
        file.name == '..' ||
        !names.add(file.name.toLowerCase()) ||
        file.size < 0 ||
        file.size > (isRecognizedImageFile(file.name) ? 256 << 20 : 1 << 20) ||
        total > 2 << 30) {
      throw const FormatException('Unsafe CBZ contents');
    }
  }
  return archive;
}

Uint8List _checkedBytes(ArchiveFile file) {
  final bytes = file.content;
  if (bytes.length != file.size || getCrc32(bytes) != file.crc32) {
    throw const FormatException('Corrupt CBZ entry');
  }
  return bytes;
}

bool archiveAlreadyUpscaledGlitch(String path) {
  final stream = InputFileStream(path);
  try {
    final archive = _open(stream);
    final marker = archive.findFile(archiveManifestGlitch);
    if (marker == null) return false;
    final manifest =
        jsonDecode(utf8.decode(_checkedBytes(marker))) as Map<String, dynamic>;
    final pages = manifest['pages'] as List;
    if (manifest['version'] != 1 ||
        pages.isEmpty ||
        pages.length !=
            archive.where((f) => isRecognizedImageFile(f.name)).length) {
      throw const FormatException('Invalid upscale manifest');
    }
    final seen = <String>{};
    for (final page in pages) {
      final file = archive.findFile(page['output'] as String);
      if (file == null ||
          !seen.add(file.name) ||
          !isUpscaledImageBytesGlitch(_checkedBytes(file))) {
        throw const FormatException('Invalid upscaled page');
      }
      file.clear();
    }
    return true;
  } finally {
    stream.closeSync();
  }
}

void validateUpscaledArchiveGlitch(
  String original,
  String result,
  String mode,
) {
  final sourceStream = InputFileStream(original);
  final resultStream = InputFileStream(result);
  try {
    final source = _open(sourceStream);
    final output = _open(resultStream, stored: true);
    final marker = output.findFile(archiveManifestGlitch);
    if (marker == null) throw const FormatException('Missing upscale manifest');
    final manifest =
        jsonDecode(utf8.decode(_checkedBytes(marker))) as Map<String, dynamic>;
    final pages = manifest['pages'] as List;
    final originals =
        source.where((f) => isRecognizedImageFile(f.name)).toList()
          ..sort((a, b) => a.name.compareTo(b.name));
    final outputs = output.where((f) => isRecognizedImageFile(f.name)).toList()
      ..sort((a, b) => a.name.compareTo(b.name));
    if (manifest['version'] != 1 ||
        manifest['mode'] != mode ||
        pages.length != originals.length ||
        outputs.length != originals.length ||
        output.length != source.length + 1) {
      throw const FormatException('CBZ page count mismatch');
    }
    for (var i = 0; i < originals.length; i++) {
      final page = pages[i] as Map<String, dynamic>;
      final out = outputs[i];
      if (page['source'] != originals[i].name ||
          page['output'] != out.name ||
          p.basenameWithoutExtension(out.name) !=
              p.basenameWithoutExtension(originals[i].name) ||
          (page['width'] as int) <= 0 ||
          (page['height'] as int) <= 0 ||
          !isUpscaledImageBytesGlitch(_checkedBytes(out))) {
        throw const FormatException('CBZ page mismatch');
      }
      out.clear();
    }
    for (final file in source.where((f) => !isRecognizedImageFile(f.name))) {
      final out = output.findFile(file.name);
      if (out == null || !listEquals(_checkedBytes(file), _checkedBytes(out))) {
        throw const FormatException('CBZ metadata mismatch');
      }
    }
  } finally {
    sourceStream.closeSync();
    resultStream.closeSync();
  }
}

void _validateResult((String, String, String) paths) =>
    validateUpscaledArchiveGlitch(paths.$1, paths.$2, paths.$3);
