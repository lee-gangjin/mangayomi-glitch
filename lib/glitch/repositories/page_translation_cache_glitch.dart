import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:mangayomi/glitch/services/atomic_json_glitch.dart';
import 'package:mangayomi/glitch/services/isolate_service_glitch.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/repositories/db_write_queue.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

String? pageCacheOwnerGlitch(Chapter? chapter) =>
    chapter?.id == null || chapter?.mangaId == null
    ? null
    : '${chapter!.mangaId}:${chapter.id}';

class PageTranslationCacheGlitch extends ChangeNotifier {
  PageTranslationCacheGlitch(this.directory);
  final Future<Directory> Function() directory;
  final _writes = DbWriteQueue();
  final _versions = <String, int>{}, _seriesVersions = <String, int>{};
  final _entries = <String, Map<String, dynamic>?>{};
  int _allVersion = 0;

  Future<Set<String>?> indexedOwners(int budget) => _writes.run(() async {
    final root = await _root();
    final owners = <String>{};
    if (await root.exists()) {
      if (await FileSystemEntity.isLink(root.path)) return null;
      final files = <String>[];
      await for (final file in root.list(followLinks: false)) {
        final name = p.basename(file.path);
        if (file is! File ||
            name.length != 64 + '.json'.length ||
            !validPath(name)) {
          continue;
        }
        if (files.length >= budget) return null;
        files.add(name);
      }
      for (final name in files) {
        final Map<String, dynamic>? row;
        try {
          row = await _entry(root, name);
        } on FormatException {
          return null;
        } on FileSystemException {
          return null;
        }
        if (row == null || row['legacy'] == true) return null;
        owners.addAll((row['owners'] as List).cast<String>());
      }
    }
    return owners;
  });

  int version(String? owner) =>
      _allVersion +
      (_versions[owner] ?? 0) +
      (_seriesVersions[owner?.split(':').first] ?? 0);
  Future<Directory> _root() async =>
      Directory(p.join((await directory()).path, 'glitch_translate'));
  static bool validOwner(String owner) {
    final ids = owner.split(':');
    return ids.length == 2 &&
        ids.every((v) => int.tryParse(v)?.toString() == v);
  }

  static bool validPath(String path) => RegExp(
    r'^(([a-f0-9]{32}|[a-f0-9]{64})\.json|ocr-v1/([a-f0-9]{32}|[a-f0-9]{64})\.json|chapters(-v2)?/[a-f0-9]{32})$',
  ).hasMatch(path);
  String _relative(Directory root, String path) =>
      p.posix.joinAll(p.split(p.relative(path, from: root.path)));

  Future<void> _safe(Directory root, String path) async {
    if (!validPath(path)) throw const FormatException('cache_path');
    var current = root.path;
    for (final segment in [...p.posix.split(path), '']) {
      if (await FileSystemEntity.type(current, followLinks: false) ==
          FileSystemEntityType.link) {
        throw const FileSystemException('cache_link');
      }
      current = p.join(current, segment);
    }
  }

  Future<Map<String, dynamic>?> _entry(Directory root, String path) async {
    final metadata = Directory(p.join(root.path, 'owners-v1'));
    await _safe(metadata, path);
    final file = File(p.join(metadata.path, path));
    if (_entries.containsKey(file.path)) return _entries[file.path];
    if (!await file.exists()) return _entries[file.path] = null;
    final row = jsonDecode(await file.readAsString());
    if (row is! Map<String, dynamic> ||
        row['legacy'] is! bool ||
        row['owners'] is! List ||
        !(row['owners'] as List).every((v) => v is String && validOwner(v))) {
      throw const FormatException('cache_index');
    }
    return _entries[file.path] = row;
  }

  Future<void> _save(
    Directory root,
    String path,
    Map<String, dynamic>? row,
  ) async {
    final metadata = Directory(p.join(root.path, 'owners-v1'));
    await _safe(metadata, path);
    final file = File(p.join(metadata.path, path));
    if (row == null) {
      if (await file.exists()) await file.delete();
    } else {
      await writeJsonFileGlitch(file, row);
    }
    if (row == null) {
      _entries.remove(file.path);
    } else {
      _entries[file.path] = row;
    }
  }

  Future<void> _record(
    Directory root,
    String path,
    String? owner, {
    required bool legacy,
  }) async {
    if (owner == null) return;
    if (!validOwner(owner)) throw const FormatException('cache_owner');
    final row = await _entry(root, path);
    final owners = ((row?['owners'] as List?) ?? []).cast<String>();
    if (owners.contains(owner)) return;
    await _save(root, path, {
      'legacy': row?['legacy'] ?? (legacy && !path.startsWith('chapters-v2/')),
      'owners': [...owners, owner],
    });
  }

  Future<T?> read<T>(
    File file,
    String? owner,
    int expected,
    Future<T?> Function() read,
  ) => _writes.run(() async {
    if (version(owner) != expected) throw const GlitchRequestCancelled();
    final root = await _root();
    final path = _relative(root, file.path);
    await _safe(root, path);
    final result = await read();
    if (version(owner) != expected) throw const GlitchRequestCancelled();
    if (result != null) await _record(root, path, owner, legacy: true);
    if (version(owner) != expected) throw const GlitchRequestCancelled();
    return result;
  });

  Future<void> write(
    File file,
    String? owner,
    int expected,
    Future<void> Function() write, {
    Iterable<File> related = const [],
  }) => _writes.run(() async {
    if (version(owner) != expected) throw const GlitchRequestCancelled();
    final root = await _root();
    for (final target in [file, ...related]) {
      final path = _relative(root, target.path);
      await _safe(root, path);
      await _record(root, path, owner, legacy: await target.exists());
    }
    await write();
    if (version(owner) != expected) throw const GlitchRequestCancelled();
  });

  Stream<(File, String)> _files(Directory root) async* {
    if (!await root.exists()) return;
    if (await FileSystemEntity.type(root.path, followLinks: false) ==
        FileSystemEntityType.link) {
      throw const FileSystemException('cache_link');
    }
    await for (final entity in root.list(recursive: true, followLinks: false)) {
      final path = _relative(root, entity.path);
      if (entity is! File || !validPath(path)) continue;
      await _safe(root, path);
      yield (entity, path);
    }
  }

  Future<Map<String?, Map<String, int>>> list() => _writes.run(() async {
    final root = await _root();
    final result = <String?, Map<String, int>>{};
    await for (final (file, path) in _files(root)) {
      final row = await _entry(root, path);
      final owners = <String?>[
        if (row == null || row['legacy'] == true) null,
        ...?((row?['owners'] as List?)?.cast<String>()),
      ];
      final size = await file.length();
      for (final owner in owners) {
        (result[owner] ??= {})[path] = size;
      }
    }
    return result;
  });

  Future<void> delete(String? owner, {bool series = false, String? onlyPath}) {
    if (onlyPath != null && !validPath(onlyPath)) {
      throw const FormatException('cache_path');
    }
    if (owner != null && !validOwner(owner)) {
      throw const FormatException('cache_owner');
    }
    bool matches(String value) => series
        ? value.split(':').first == owner!.split(':').first
        : value == owner;
    if (owner == null) {
      _allVersion++;
    } else if (series) {
      final id = owner.split(':').first;
      _seriesVersions[id] = (_seriesVersions[id] ?? 0) + 1;
    } else {
      _versions[owner] = (_versions[owner] ?? 0) + 1;
    }
    notifyListeners();
    return _writes.run(() async {
      final root = await _root();
      final plan =
          <(File, String, Map<String, dynamic>?, Map<String, dynamic>?)>[];
      await for (final (file, path) in _files(root)) {
        if (onlyPath != null &&
            path != onlyPath &&
            !(owner == null && path.startsWith('chapters'))) {
          continue;
        }
        final row = await _entry(root, path);
        final owners = ((row?['owners'] as List?) ?? []).cast<String>();
        final legacy = row == null || row['legacy'] == true;
        if (owner == null ? !legacy : !owners.any(matches)) continue;
        final remaining = owner == null
            ? owners
            : owners.where((v) => !matches(v)).toList();
        final keepLegacy = owner != null && legacy;
        plan.add((
          file,
          path,
          row,
          remaining.isEmpty && !keepLegacy
              ? null
              : {'legacy': keepLegacy, 'owners': remaining},
        ));
      }
      for (final (file, path, before, after) in plan) {
        await _save(root, path, after);
        if (after != null) continue;
        try {
          await file.delete();
        } catch (_) {
          await _save(root, path, before);
          rethrow;
        }
      }
    });
  }

  Future<void> clearAll(Future<void> Function() clear) {
    _allVersion++;
    notifyListeners();
    return _writes.run(() async {
      try {
        await clear();
      } finally {
        _entries.clear();
      }
    });
  }
}

var pageTranslationCacheGlitch = PageTranslationCacheGlitch(
  getApplicationSupportDirectory,
);
