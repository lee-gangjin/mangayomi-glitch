import 'package:mangayomi/utils/enum_map.dart';

import 'dart:convert';
import 'dart:io';

import 'package:mangayomi/utils/atomic_json.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/repositories/db_write_queue.dart';
import 'package:path_provider/path_provider.dart';

class ExtensionUpscaleSettingGlitch<T extends Enum>
    extends AsyncNotifier<Map<int, T>> {
  ExtensionUpscaleSettingGlitch(
    this.fileName,
    this.values, {
    this.directory = getApplicationSupportDirectory,
  });

  final String fileName;
  final List<T> values;
  final Future<Directory> Function() directory;
  final _writes = DbWriteQueue();

  Future<File> _file() async => File('${(await directory()).path}/$fileName');

  @override
  Future<Map<int, T>> build() async {
    try {
      final raw = jsonDecode(await (await _file()).readAsString());
      return Map.unmodifiable(decodeEnumMapGlitch(raw, values));
    } on FormatException {
      return {};
    } on FileSystemException catch (error) {
      if (error.osError?.errorCode == 2) return {};
      rethrow;
    }
  }

  Future<void> setMode(int sourceId, T? mode) => _writes.run(() async {
    final current = await future;
    if (current[sourceId] == mode) return;
    final next = Map<int, T>.of(current);
    if (mode == null) {
      next.remove(sourceId);
    } else {
      next[sourceId] = mode;
    }
    await _save(next);
  });

  Future<void> replaceModes(Map<int, T> modes) {
    final snapshot = Map<int, T>.unmodifiable(modes);
    return _writes.run(() async {
      if (mapEquals(await future, snapshot)) return;
      await _save(snapshot);
    });
  }

  Future<void> _save(Map<int, T> next) async {
    final file = await _file();
    await writeJsonFileGlitch(file, encodeEnumMapGlitch(next));
    if (ref.mounted) state = AsyncData(Map.unmodifiable(next));
  }
}
