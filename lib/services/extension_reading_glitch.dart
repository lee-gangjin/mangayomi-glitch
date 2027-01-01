import 'package:mangayomi/utils/enum_map.dart';

import 'dart:convert';
import 'dart:io';

import 'package:mangayomi/utils/atomic_json.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/repositories/db_write_queue.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/utils/log/logger.dart';
import 'package:path_provider/path_provider.dart';

class ExtensionReadingStoreGlitch {
  ExtensionReadingStoreGlitch(this.directory);

  final Future<Directory> Function() directory;
  static const fileName = 'glitch_extension_reading.json';

  Future<File> _file() async => File('${(await directory()).path}/$fileName');

  Future<Map<int, ReaderMode>> load() async {
    try {
      final file = await _file();
      if (!await file.exists()) return {};
      final raw = jsonDecode(await file.readAsString());
      return decodeEnumMapGlitch(raw, ReaderMode.values);
    } catch (error) {
      AppLogger.log(
        'Extension reading settings: $error',
        logLevel: LogLevel.warning,
      );
      return {};
    }
  }

  Future<void> save(Map<int, ReaderMode> modes) async {
    final file = await _file();
    await writeJsonFileGlitch(file, encodeEnumMapGlitch(modes));
  }
}

class ExtensionReadingGlitch {
  static Map<int, ReaderMode> current = const {};

  static Future<void> load([ExtensionReadingStoreGlitch? store]) async {
    current = Map.unmodifiable(
      await (store ??
              ExtensionReadingStoreGlitch(getApplicationSupportDirectory))
          .load(),
    );
  }
}

class ExtensionReadingNotifierGlitch extends Notifier<Map<int, ReaderMode>> {
  ExtensionReadingNotifierGlitch([ExtensionReadingStoreGlitch? store])
    : _store =
          store ?? ExtensionReadingStoreGlitch(getApplicationSupportDirectory);

  final ExtensionReadingStoreGlitch _store;
  final _writes = DbWriteQueue();

  @override
  Map<int, ReaderMode> build() => ExtensionReadingGlitch.current;

  Future<void> setMode(int sourceId, ReaderMode? mode) => _update((current) {
    final next = Map<int, ReaderMode>.of(current);
    if (mode == null) {
      next.remove(sourceId);
    } else {
      next[sourceId] = mode;
    }
    return next;
  });

  Future<void> replaceModes(Map<int, ReaderMode> modes) {
    final snapshot = Map<int, ReaderMode>.unmodifiable(modes);
    return _update((_) => snapshot);
  }

  Future<void> _update(
    Map<int, ReaderMode> Function(Map<int, ReaderMode>) change,
  ) async {
    final result = _writes.run(() async {
      final next = change(ExtensionReadingGlitch.current);
      if (mapEquals(next, ExtensionReadingGlitch.current)) return;
      await _store.save(next);
      ExtensionReadingGlitch.current = Map.unmodifiable(next);
      if (ref.mounted) state = ExtensionReadingGlitch.current;
    });
    await result;
  }
}

final extensionReadingGlitchProvider =
    NotifierProvider<ExtensionReadingNotifierGlitch, Map<int, ReaderMode>>(
      ExtensionReadingNotifierGlitch.new,
    );
