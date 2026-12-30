import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/glitch/services/atomic_json_glitch.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/repositories/db_write_queue.dart';
import 'package:mangayomi/utils/log/logger.dart';
import 'package:path_provider/path_provider.dart';

class PageTurnStoreGlitch {
  PageTurnStoreGlitch(this.directory);

  final Future<Directory> Function() directory;
  static const fileName = 'glitch_page_turn.json';
  static const key = 'skip_ltr';

  Future<File> _file() async =>
      File('${(await directory()).path}${Platform.pathSeparator}$fileName');

  Future<bool> load() async {
    try {
      final file = await _file();
      if (!await file.exists()) return false;
      final json = jsonDecode(await file.readAsString());
      return json is Map && json[key] == true;
    } catch (e) {
      AppLogger.log(
        'Page turn: could not read config, using defaults: $e',
        logLevel: LogLevel.warning,
      );
      return false;
    }
  }

  Future<void> save(bool skipLtr) async {
    final file = await _file();
    await writeJsonFileGlitch(file, {key: skipLtr});
  }
}

class PageTurnGlitch {
  PageTurnGlitch._();

  static bool skipLtr = false;
  static Future<void>? _loading;

  static Future<void> load([PageTurnStoreGlitch? store]) => _loading ??=
      (store ?? PageTurnStoreGlitch(getApplicationSupportDirectory))
          .load()
          .then((value) => skipLtr = value);
}

bool pageTurnAnimatedGlitch(ReaderMode mode, {bool? skipLtr}) =>
    !((skipLtr ?? PageTurnGlitch.skipLtr) && mode == ReaderMode.ltr);

class PageTurnNotifierGlitch extends Notifier<bool> {
  PageTurnNotifierGlitch([PageTurnStoreGlitch? store])
    : _store = store ?? PageTurnStoreGlitch(getApplicationSupportDirectory);

  final PageTurnStoreGlitch _store;
  Future<void>? _loaded;
  final _writes = DbWriteQueue();

  @override
  bool build() {
    _loaded = _store.load().then((value) {
      PageTurnGlitch.skipLtr = value;
      if (ref.mounted) state = value;
    });
    return PageTurnGlitch.skipLtr;
  }

  Future<void> get ready => _loaded ?? Future.value();

  Future<void> setSkipLtr(bool value) => _writes.run(() async {
    await ready;
    await _store.save(value);
    PageTurnGlitch.skipLtr = value;
    if (ref.mounted) state = value;
  });
}

final pageTurnGlitchProvider = NotifierProvider<PageTurnNotifierGlitch, bool>(
  PageTurnNotifierGlitch.new,
);
