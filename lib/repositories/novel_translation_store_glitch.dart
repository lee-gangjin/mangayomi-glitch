import 'package:path/path.dart' as p;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'package:crypto/crypto.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/repositories/db_write_queue.dart';
import 'package:path_provider/path_provider.dart';

class NovelTranslationJobGlitch {
  const NovelTranslationJobGlitch({
    required this.chapterId,
    required this.mangaId,
    required this.identity,
    required this.source,
    required this.target,
    this.error,
    this.running = false,
    this.finished = false,
    this.generation = 0,
  });
  final int chapterId, mangaId;
  final int generation;
  final String identity, source, target;
  final String? error;
  final bool running;
  final bool finished;
  String get key => sha256
      .convert(utf8.encode(jsonEncode([identity, source, target])))
      .toString();
  bool sameTask(NovelTranslationJobGlitch other) =>
      other.chapterId == chapterId &&
      other.mangaId == mangaId &&
      other.identity == identity &&
      other.source == source &&
      other.target == target &&
      other.generation == generation;
  @override
  bool operator ==(Object other) =>
      other is NovelTranslationJobGlitch &&
      sameTask(other) &&
      error == other.error &&
      running == other.running &&
      finished == other.finished;
  @override
  int get hashCode => Object.hash(
    chapterId,
    mangaId,
    identity,
    source,
    target,
    generation,
    error,
    running,
    finished,
  );
  static String chapterIdentity(Chapter chapter, Manga manga) => jsonEncode([
    manga.sourceId,
    manga.source,
    manga.lang,
    manga.link,
    chapter.url,
    chapter.archivePath,
  ]);
  factory NovelTranslationJobGlitch.forChapter(
    Chapter chapter,
    Manga manga,
    String source,
    String target, {
    int generation = 0,
  }) => NovelTranslationJobGlitch(
    chapterId: chapter.id!,
    mangaId: manga.id!,
    identity: chapterIdentity(chapter, manga),
    generation: generation,
    source: source,
    target: target,
  );
  NovelTranslationJobGlitch withError(
    String? value, {
    bool running = false,
    bool finished = false,
  }) => NovelTranslationJobGlitch(
    chapterId: chapterId,
    mangaId: mangaId,
    identity: identity,
    source: source,
    target: target,
    error: value,
    running: running,
    finished: finished,
    generation: generation,
  );
  Map<String, dynamic> toJson() => {
    'chapter': chapterId,
    'manga': mangaId,
    'identity': identity,
    'source': source,
    'target': target,
    if (error != null) 'error': error,
    'finished': finished,
    'generation': generation,
  };
  factory NovelTranslationJobGlitch.fromJson(Map<String, dynamic> json) =>
      NovelTranslationJobGlitch(
        chapterId: json['chapter'] as int,
        mangaId: json['manga'] as int,
        identity: json['identity'] as String,
        source: json['source'] as String,
        target: json['target'] as String,
        error: json['error'] as String?,
        finished: json['finished'] == true,
        generation: json['generation'] as int? ?? 0,
      );
}

class NovelTranslationStoreGlitch extends ChangeNotifier {
  NovelTranslationStoreGlitch(this.directory);
  final Future<Directory> Function() directory;
  final _writes = DbWriteQueue();
  int _serial = 0, _allVersion = 0;
  final _seriesVersions = <int, int>{};
  final _chapterVersions = <(int, int), int>{};
  int version(int mangaId, int chapterId) =>
      _chapterVersions[(mangaId, chapterId)] ??
      _seriesVersions[mangaId] ??
      _allVersion;

  Future<({Map<String, int> owners, Map<String, int> unclassified})>
  cachedChapters() => _writes.run(() async {
    final root = await _root();
    final owners = <String, int>{};
    final unclassified = <String, int>{};
    if (!await root.exists()) {
      return (owners: owners, unclassified: unclassified);
    }
    await for (final entry in root.list(followLinks: false)) {
      if (entry is! Directory) continue;
      final folder = entry.uri.pathSegments.where((v) => v.isNotEmpty).last;
      await for (final file in entry.list(followLinks: false)) {
        if (file is! File || !file.path.endsWith('.json')) continue;
        final owner = _cacheOwner(folder, file.uri.pathSegments.last);
        if (owner == null) {
          unclassified[p.posix.joinAll(
            p.split(p.relative(file.path, from: root.path)),
          )] = await file
              .length();
          continue;
        }
        owners[owner] = (owners[owner] ?? 0) + await file.length();
      }
    }
    return (owners: owners, unclassified: unclassified);
  });

  String? _cacheOwner(String folder, String filename) {
    final chapter = RegExp(r'^(-?\d+)-[a-f0-9]{64}\.json$')
        .firstMatch(filename)?[1];
    if (int.tryParse(folder)?.toString() != folder ||
        chapter == null ||
        int.tryParse(chapter)?.toString() != chapter) {
      return null;
    }
    return '$folder:$chapter';
  }

  Future<void> removeUnclassified(String path) => _writes.run(() async {
    final parts = p.posix.split(path);
    if (parts.length != 2 ||
        parts.any(
          (v) => v == '.' || v == '..' || v.contains('\\') || v.contains(':'),
        ) ||
        p.posix.isAbsolute(path) ||
        !path.endsWith('.json') ||
        _cacheOwner(parts.first, parts.last) != null) {
      throw const FormatException('cache_path');
    }
    final root = await _root();
    final file = File(p.joinAll([root.path, ...parts]));
    for (final target in [root.path, file.parent.path, file.path]) {
      if (await FileSystemEntity.type(target, followLinks: false) ==
          FileSystemEntityType.link) {
        throw const FileSystemException('cache_link');
      }
    }
    if (await file.exists()) await file.delete();
  });

  Future<void> clear({int? mangaId}) {
    if (mangaId == null) {
      _allVersion = ++_serial;
      _seriesVersions.clear();
      _chapterVersions.clear();
    } else {
      _seriesVersions[mangaId] = ++_serial;
      _chapterVersions.removeWhere((key, _) => key.$1 == mangaId);
    }
    notifyListeners();
    return _writes.run(() async {
      final root = await _root();
      if (mangaId != null) {
        final series = Directory('${root.path}/$mangaId');
        if (await series.exists()) await series.delete(recursive: true);
      } else if (await root.exists()) {
        await for (final entry in root.list()) {
          if (entry is Directory) await entry.delete(recursive: true);
        }
      }
    });
  }

  Future<Directory> _root() async {
    final root = Directory(
      '${(await directory()).path}/glitch_novel_translations_v1',
    );
    if (await FileSystemEntity.type(root.path, followLinks: false) ==
        FileSystemEntityType.link) {
      throw const FileSystemException('cache_link');
    }
    return root;
  }

  Future<File> _file(NovelTranslationJobGlitch job) async => File(
    '${(await _root()).path}/${job.mangaId}/${job.chapterId}-${job.key}.json',
  );

  Future<bool> contains(NovelTranslationJobGlitch job) async =>
      (await _file(job)).exists();

  Future<void> remove(NovelTranslationJobGlitch job) => _writes.run(() async {
    final file = await _file(job);
    if (await file.exists()) await file.delete();
  });

  Future<void> removeChapter(int mangaId, int chapterId) {
    _chapterVersions[(mangaId, chapterId)] = ++_serial;
    notifyListeners();
    return _writes.run(() async {
      final dir = Directory('${(await _root()).path}/$mangaId');
      if (!await dir.exists()) return;
      await for (final file in dir.list()) {
        if (file is File &&
            file.uri.pathSegments.last.startsWith('$chapterId-')) {
          await file.delete();
        }
      }
    });
  }

  Future<String?> read(
    NovelTranslationJobGlitch job,
    String original, {
    String? context,
  }) async {
    final expected = version(job.mangaId, job.chapterId);
    final result = await compute(_readTranslation, (
      (await _file(job)).path,
      job.identity,
      original,
      context,
    ));
    return expected == version(job.mangaId, job.chapterId) ? result : null;
  }

  Future<bool> save(
    NovelTranslationJobGlitch job,
    String original,
    String translated, {
    int? expectedVersion,
    String? context,
  }) {
    final expected = expectedVersion ?? version(job.mangaId, job.chapterId);
    return _writes.run(() async {
      if (expected != version(job.mangaId, job.chapterId)) return false;
      await compute(_saveTranslation, (
        (await _file(job)).path,
        {...job.toJson(), 'context': context},
        original,
        translated,
      ));
      return expected == version(job.mangaId, job.chapterId);
    });
  }

  Future<String?> original(Chapter chapter, Manga manga) async {
    if (manga.id == null || chapter.id == null) return null;
    final expected = version(manga.id!, chapter.id!);
    try {
      final result = await compute(_readOriginal, (
        '${(await _root()).path}/${manga.id}',
        '${chapter.id}-',
        NovelTranslationJobGlitch.chapterIdentity(chapter, manga),
      ));
      return expected == version(manga.id!, chapter.id!) ? result : null;
    } on FileSystemException {
      return null;
    }
  }

  Future<List<NovelTranslationJobGlitch>> loadQueue() async {
    final file = File('${(await _root()).path}/queue.json');
    if (!await file.exists()) return [];
    final data = await compute(jsonDecode, await file.readAsString()) as List;
    return data
        .map(
          (e) => NovelTranslationJobGlitch.fromJson(e as Map<String, dynamic>),
        )
        .toList();
  }

  Future<void> saveQueue(List<NovelTranslationJobGlitch> jobs) =>
      _writes.run(() async {
        final file = File('${(await _root()).path}/queue.json');
        await file.parent.create(recursive: true);
        final staged = File('${file.path}.tmp');
        await staged.writeAsString(
          await compute(jsonEncode, jobs.map((e) => e.toJson()).toList()),
          flush: true,
        );
        await staged.rename(file.path);
      });
}

final novelTranslationStoreGlitch = NovelTranslationStoreGlitch(
  getApplicationSupportDirectory,
);

Future<String?> _readTranslation((String, String, String, String?) args) async {
  final (path, identity, original, context) = args;
  final file = File(path);
  if (!await file.exists()) return null;
  try {
    final data = jsonDecode(await file.readAsString());
    if (data is! Map || data['translated'] is! String) return null;
    return data['identity'] == identity &&
            data['original'] == original &&
            data['context'] == context
        ? data['translated'] as String
        : null;
  } on FormatException {
    return null;
  } on FileSystemException {
    return null;
  }
}

Future<void> _saveTranslation(
  (String, Map<String, dynamic>, String, String) args,
) async {
  final (path, job, original, translated) = args;
  final file = File(path);
  await file.parent.create(recursive: true);
  final staged = File('$path.tmp');
  try {
    await staged.writeAsString(
      jsonEncode({...job, 'original': original, 'translated': translated}),
      flush: true,
    );
    await staged.rename(path);
  } finally {
    if (await staged.exists()) await staged.delete();
  }
}

Future<String?> _readOriginal((String, String, String) args) async {
  final (path, prefix, identity) = args;
  final directory = Directory(path);
  if (!await directory.exists()) return null;
  await for (final file in directory.list()) {
    if (file is! File ||
        !file.uri.pathSegments.last.startsWith(prefix) ||
        !file.path.endsWith('.json')) {
      continue;
    }
    try {
      final data = jsonDecode(await file.readAsString());
      if (data is Map &&
          data['identity'] == identity &&
          data['original'] is String) {
        return data['original'] as String;
      }
    } on FormatException {
      continue;
    }
  }
  return null;
}
