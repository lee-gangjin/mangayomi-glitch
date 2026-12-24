import 'dart:async';
import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:convert/convert.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/glitch/services/backup_exclusion_glitch.dart';
import 'package:mangayomi/utils/log/logger.dart';
import 'package:path_provider/path_provider.dart';

import 'model_catalog_glitch.dart';
import 'upscale_glitch.dart';

Future<Directory> upscaleModelDirectoryGlitch() async {
  if (Platform.isWindows) return getApplicationCacheDirectory();
  final support = await getApplicationSupportDirectory();
  return Platform.isAndroid
      ? Directory('${support.parent.path}/no_backup')
      : support;
}

class UpscaleModelStoreGlitch extends ChangeNotifier {
  UpscaleModelStoreGlitch({
    this.directory = upscaleModelDirectoryGlitch,
    this.oldDirectory,
    String? platform,
    this.baseUrl =
        'https://codeflation.com/api/v4/projects/357/packages/generic/reader-models/$upscaleModelRevisionGlitch',
    Map<String, dynamic>? catalog,
  }) : platform =
           platform ??
           (Platform.isAndroid
               ? 'android'
               : Platform.isIOS || Platform.isMacOS
               ? 'apple'
               : 'desktop'),
       catalog = catalog ?? upscaleModelCatalogGlitch;

  static final instance = UpscaleModelStoreGlitch(
    oldDirectory: getApplicationCacheDirectory,
  );
  final Future<Directory> Function() directory;
  final Future<Directory> Function()? oldDirectory;
  final String platform;
  final String baseUrl;
  final Map<String, dynamic> catalog;
  final installedModes = <int>{};
  final preparing = <int>{};
  final progress = <int, double>{};
  final _clients = <int, HttpClient>{};
  final _cancelled = <int>{};
  final _using = <int, int>{};
  final _removing = <int>{};
  final _verified = <int, String>{};
  Future<void>? _loading;
  final _unmoved = <int, String>{};
  Directory? _root;
  int revision = 0;

  String get _bundlePlatform => platform == 'android' ? 'desktop' : platform;

  String bundleName(int mode) => catalog.containsKey('$platform-$mode')
      ? '$platform-$mode'
      : '$_bundlePlatform-$mode';

  Map<String, dynamic> spec(int mode) =>
      Map<String, dynamic>.from(catalog[bundleName(mode)] as Map);
  int sizeFor(int mode, {bool installed = false}) => installed
      ? (spec(mode)['files'] as Map).values.fold<int>(
          0,
          (sum, file) => sum + (file['size'] as int),
        )
      : spec(mode)['size'] as int;
  void _changed() {
    revision++;
    notifyListeners();
  }

  Future<void> load() =>
      _loading ??= _load().catchError((Object error, StackTrace stack) {
        _loading = null;
        Error.throwWithStackTrace(error, stack);
      });

  Future<void> _load() async {
    final models = Directory('${(await directory()).path}/glitch_models');
    _root = Directory('${models.path}/$upscaleModelRevisionGlitch/$platform');
    await _root!.create(recursive: true);
    excludeFromBackupGlitch(models);
    final old = await _oldModels(models);
    final oldRoot = '${old?.path}/$upscaleModelRevisionGlitch/$platform';
    var moved = true;
    for (final mode in [
      for (final mode in MangaUpscaleModeGlitch.values)
        if (mode.hasModel) mode.nativeMode,
      20,
      21,
    ]) {
      if (!catalog.containsKey(bundleName(mode))) {
        final stale = Directory('${_root!.path}/$mode');
        if (await stale.exists()) await stale.delete(recursive: true);
        continue;
      }
      for (final path in [
        '${_root!.path}/$mode.part',
        '${_root!.path}/$mode.zip.part',
      ]) {
        try {
          final type = await FileSystemEntity.type(path, followLinks: false);
          if (type == FileSystemEntityType.directory) {
            await Directory(path).delete(recursive: true);
          } else if (type == FileSystemEntityType.file) {
            await File(path).delete();
          } else if (type == FileSystemEntityType.link) {
            await Link(path).delete();
          }
        } catch (_) {}
      }
      final target = Directory('${_root!.path}/$mode');
      final previous = Directory('$oldRoot/$mode');
      final move =
          old != null && !await target.exists() && await previous.exists();
      final folder = move ? previous : target;
      if (!await folder.exists()) continue;
      final valid = await compute(verifyUpscaleModelGlitch, (
        folder.path,
        spec(mode),
      ));
      if (valid != true) {
        moved = false;
        if (valid == false) await folder.delete(recursive: true);
        continue;
      }
      if (move) {
        try {
          await previous.rename(target.path);
        } on FileSystemException catch (error) {
          AppLogger.log(
            'Model ${bundleName(mode)} move failed: $error',
            logLevel: LogLevel.error,
          );
          moved = false;
          if (await previous.exists()) _unmoved[mode] = previous.path;
        }
      }
      installedModes.add(mode);
    }
    if (old != null && moved) {
      try {
        await old.delete(recursive: true);
        // ignore: empty_catches
      } on FileSystemException {}
    }
    _changed();
  }

  Future<Directory?> _oldModels(Directory models) async {
    if (oldDirectory == null) return null;
    try {
      final old = Directory('${(await oldDirectory!()).path}/glitch_models');
      return old.path != models.path && await old.exists() ? old : null;
    } catch (_) {
      return null;
    }
  }

  String _folder(int mode) => _unmoved[mode] ?? '${_root!.path}/$mode';

  Future<String?> pathFor(int mode) async {
    await load();
    if (_removing.contains(mode) || !installedModes.contains(mode)) return null;
    final path = _folder(mode);
    final stamp = _stamp(path, spec(mode));
    if (_verified[mode] != stamp) {
      if (await compute(verifyUpscaleModelGlitch, (path, spec(mode))) != true) {
        installedModes.remove(mode);
        _changed();
        return null;
      }
      _verified[mode] = stamp;
    }
    return path;
  }

  String _stamp(String directory, Map<String, dynamic> spec) {
    final parts = <String>[];
    for (final name in (spec['files'] as Map).keys) {
      final file = '$directory/$name';
      final stat = FileStat.statSync(file);
      parts.add(
        '$name:${FileSystemEntity.typeSync(file, followLinks: false)}:'
        '${stat.size}:${stat.modified}',
      );
    }
    return parts.join('|');
  }

  Future<String?> acquire(int mode) async {
    _using[mode] = (_using[mode] ?? 0) + 1;
    try {
      final path = await pathFor(mode);
      if (path == null) release(mode);
      return path;
    } catch (_) {
      release(mode);
      rethrow;
    }
  }

  void release(int mode) {
    final count = _using[mode] ?? 0;
    if (count <= 1) {
      _using.remove(mode);
    } else {
      _using[mode] = count - 1;
    }
  }

  void cancel(int mode) {
    _cancelled.add(mode);
    _clients[mode]?.close(force: true);
  }

  Future<void> download(int mode) async {
    await load();
    if (progress.containsKey(mode) ||
        installedModes.contains(mode) ||
        _removing.contains(mode) ||
        _using.containsKey(mode)) {
      return;
    }
    final metadata = spec(mode);
    final file = File('${_root!.path}/$mode.zip.part');
    final staged = Directory('${_root!.path}/$mode.part');
    final target = Directory('${_root!.path}/$mode');
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 30);
    _clients[mode] = client;
    _cancelled.remove(mode);
    progress[mode] = 0;
    _changed();
    IOSink? sink;
    var stage = 'download';
    try {
      final request = await client.getUrl(
        Uri.parse('$baseUrl/${bundleName(mode)}.zip'),
      );
      final response = await request.close().timeout(
        const Duration(seconds: 30),
      );
      if (response.statusCode != HttpStatus.ok) {
        throw HttpException('HTTP ${response.statusCode}');
      }
      sink = file.openWrite();
      sink.done.ignore();
      var size = 0;
      await for (final bytes in response.timeout(const Duration(seconds: 30))) {
        if (_cancelled.contains(mode)) throw StateError('Cancelled');
        size += bytes.length;
        if (size > (metadata['size'] as int)) {
          throw const FormatException('Model size');
        }
        sink.add(bytes);
        await sink.flush();
        final next = size / (metadata['size'] as int);
        if (next - progress[mode]! >= 0.01) {
          progress[mode] = next;
          _changed();
        }
      }
      await sink.close();
      sink = null;
      stage = 'verify';
      if (size != metadata['size'] ||
          (await sha256.bind(file.openRead()).first).toString() !=
              metadata['sha256']) {
        throw const FormatException('Model checksum');
      }
      stage = 'extract';
      if (await staged.exists()) await staged.delete(recursive: true);
      await compute(extractUpscaleModelGlitch, (
        file.path,
        staged.path,
        metadata,
      ));
      if (_cancelled.contains(mode)) throw StateError('Cancelled');
      stage = 'install';
      if (await target.exists()) await target.delete(recursive: true);
      await staged.rename(target.path);
      _unmoved.remove(mode);
      _verified.remove(mode);
      installedModes.add(mode);
      AppLogger.log('Model ${bundleName(mode)} installed');
    } catch (error) {
      if (_cancelled.contains(mode)) return;
      AppLogger.log(
        'Model ${bundleName(mode)} $stage failed: $error',
        logLevel: LogLevel.error,
      );
      rethrow;
    } finally {
      try {
        await sink?.close();
      } catch (_) {}
      client.close(force: true);
      try {
        if (await file.exists()) await file.delete();
      } catch (_) {}
      try {
        if (await staged.exists()) await staged.delete(recursive: true);
      } catch (_) {}
      _clients.remove(mode);
      progress.remove(mode);
      _cancelled.remove(mode);
      _changed();
    }
  }

  Future<void> prepare(int mode, Future<void> Function() work) async {
    preparing.add(mode);
    _changed();
    try {
      await work();
    } finally {
      preparing.remove(mode);
      _changed();
    }
  }

  Future<void> remove(int mode) async {
    await load();
    if (progress.containsKey(mode) ||
        _using.containsKey(mode) ||
        !_removing.add(mode)) {
      throw StateError('Model in use');
    }
    try {
      final folder = Directory(_folder(mode));
      if (await folder.exists()) await folder.delete(recursive: true);
      _verified.remove(mode);
      installedModes.remove(mode);
      _changed();
    } finally {
      _removing.remove(mode);
    }
  }
}

bool? verifyUpscaleModelGlitch((String, Map<String, dynamic>) request) {
  final (directory, spec) = request;
  final files = spec['files'] as Map;
  if (FileSystemEntity.typeSync(directory, followLinks: false) !=
      FileSystemEntityType.directory) {
    return null;
  }
  for (final entry in files.entries) {
    if ((entry.key as String)
            .split('/')
            .any((part) => part.isEmpty || part == '..') ||
        entry.key.contains('\\') ||
        entry.key.contains(':')) {
      return null;
    }
    final file = File('$directory/${entry.key}');
    try {
      var parent = file.parent;
      while (parent.path != directory) {
        if (FileSystemEntity.typeSync(parent.path, followLinks: false) !=
            FileSystemEntityType.directory) {
          return null;
        }
        parent = parent.parent;
      }
      if (FileSystemEntity.typeSync(file.path, followLinks: false) !=
          FileSystemEntityType.file) {
        return null;
      }
      if (file.lengthSync() != entry.value['size'] ||
          _sha256FileSync(file) != entry.value['sha256']) {
        return false;
      }
    } on FileSystemException {
      return null;
    }
  }
  return true;
}

String _sha256FileSync(File file) {
  final digest = AccumulatorSink<Digest>();
  final input = sha256.startChunkedConversion(digest);
  final handle = file.openSync();
  try {
    final buffer = Uint8List(1 << 20);
    for (
      var n = handle.readIntoSync(buffer);
      n > 0;
      n = handle.readIntoSync(buffer)
    ) {
      input.add(Uint8List.sublistView(buffer, 0, n));
    }
  } finally {
    handle.closeSync();
  }
  input.close();
  return digest.events.single.toString();
}

void extractUpscaleModelGlitch((String, String, Map<String, dynamic>) request) {
  final (zip, directory, spec) = request;
  final expected = spec['files'] as Map;
  final seen = <String>{};
  final input = InputFileStream(zip);
  try {
    final archive = ZipDecoder().decodeStream(input);
    for (final entry in archive.files) {
      if (!entry.isFile ||
          entry.isSymbolicLink ||
          !expected.containsKey(entry.name) ||
          !seen.add(entry.name) ||
          entry.name.split('/').any((p) => p == '..' || p.isEmpty) ||
          entry.name.contains('\\') ||
          entry.name.contains(':')) {
        throw const FormatException('Invalid model archive');
      }
      final metadata = expected[entry.name];
      if (entry.size != metadata['size']) {
        throw const FormatException('Model file size');
      }
      final file = File('$directory/${entry.name}');
      file.parent.createSync(recursive: true);
      final output = OutputFileStream(file.path);
      try {
        entry.writeContent(output);
      } finally {
        output.closeSync();
      }
      if (file.lengthSync() != metadata['size'] ||
          _sha256FileSync(file) != metadata['sha256']) {
        throw const FormatException('Model file checksum');
      }
    }
  } finally {
    input.closeSync();
  }
  if (seen.length != expected.length) {
    throw const FormatException('Incomplete model archive');
  }
}

final upscaleModelChangesProviderGlitch = Provider<int>((ref) {
  final store = UpscaleModelStoreGlitch.instance;
  store.addListener(ref.invalidateSelf);
  ref.onDispose(() => store.removeListener(ref.invalidateSelf));
  return store.revision;
});

final installedUpscaleModelsProviderGlitch = FutureProvider<Set<int>>((
  ref,
) async {
  ref.watch(
    upscaleModelChangesProviderGlitch.select(
      (_) => UpscaleModelStoreGlitch.instance.installedModes.join(','),
    ),
  );
  final store = UpscaleModelStoreGlitch.instance;
  await store.load();
  return Set.of(store.installedModes);
});
