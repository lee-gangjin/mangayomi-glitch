import 'dart:convert';
import 'dart:io';

import 'package:mangayomi/glitch/services/atomic_json_glitch.dart';
import 'package:mangayomi/repositories/db_write_queue.dart';
import 'package:path_provider/path_provider.dart';

class SubtitleTranslationCacheGlitch {
  SubtitleTranslationCacheGlitch(this.directory);
  final Future<Directory> Function() directory;
  final _writes = DbWriteQueue();

  Future<File> _file(String key) async {
    if (!RegExp(r'^[a-f0-9]{64}$').hasMatch(key)) {
      throw const FormatException('subtitle_cache_key');
    }
    final root = Directory(
      '${(await directory()).path}/glitch_subtitle_translations_v1',
    );
    final file = File('${root.path}/$key.json');
    if (await FileSystemEntity.isLink(root.path) ||
        await FileSystemEntity.isLink(file.path)) {
      throw const FileSystemException('subtitle_cache_link');
    }
    return file;
  }

  Future<Map<String, String>> read(String key) async {
    try {
      final file = await _file(key);
      if (!await file.exists() || await file.length() > 2 * 1024 * 1024) {
        return {};
      }
      final json = jsonDecode(await file.readAsString());
      if (json is! Map || json.length > 512) return {};
      return {
        for (final entry in json.entries)
          if (entry.key is String &&
              entry.key.length < 256 &&
              entry.value is String &&
              entry.value.length <= 65536)
            entry.key as String: entry.value as String,
      };
    } on FileSystemException {
      return {};
    } on FormatException {
      return {};
    }
  }

  Future<void> write(String key, Map<String, String> values) =>
      _writes.run(() async {
        final file = await _file(key);
        final merged = {...await read(key)};
        for (final entry in values.entries) {
          merged.remove(entry.key);
          merged[entry.key] = entry.value;
        }
        while (merged.length > 512) {
          merged.remove(merged.keys.first);
        }
        var encoded = jsonEncode(merged);
        while (utf8.encode(encoded).length > 2 * 1024 * 1024 &&
            merged.isNotEmpty) {
          merged.remove(merged.keys.first);
          encoded = jsonEncode(merged);
        }
        await writeTextFileGlitch(file, encoded);
        final files = <({File file, DateTime modified})>[];
        await for (final item in file.parent.list(followLinks: false)) {
          if (item is File &&
              RegExp(r'/[a-f0-9]{64}\.json$')
                  .hasMatch(item.path.replaceAll(r'\', '/'))) {
            files.add((file: item, modified: await item.lastModified()));
          }
        }
        files.sort((a, b) => b.modified.compareTo(a.modified));
        for (final old in files.skip(64)) {
          await old.file.delete();
        }
      });
}

final subtitleTranslationCacheGlitch = SubtitleTranslationCacheGlitch(
  getApplicationCacheDirectory,
);
