import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:mangayomi/glitch/services/atomic_json_glitch.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/repositories/db_write_queue.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/services/update_errors_provider.dart';
import 'package:mangayomi/utils/log/logger.dart';
import 'package:path_provider/path_provider.dart';

const libraryUpdateConcurrencyChoicesGlitch = <int>[1, 2, 3, 4, 5];
const libraryUpdateConcurrencyDefaultGlitch = 3;
const libraryUpdatePerSourceChoicesGlitch = <int>[
  1,
  2,
  3,
  4,
  5,
  6,
  7,
  8,
  9,
  10,
];
const libraryUpdatePerSourceDefaultGlitch = 2;

class LibraryUpdateConfigGlitch {
  const LibraryUpdateConfigGlitch({
    this.concurrency = libraryUpdateConcurrencyDefaultGlitch,
    this.perSource = libraryUpdatePerSourceDefaultGlitch,
    this.hideToast = false,
  });

  final int concurrency;

  final int perSource;

  final bool hideToast;

  static const defaults = LibraryUpdateConfigGlitch();

  static int _read(Object? value, int fallback, List<int> choices) {
    final parsed = value is int ? value : int.tryParse('$value');
    if (parsed == null) return fallback;
    return parsed.clamp(choices.first, choices.last);
  }

  factory LibraryUpdateConfigGlitch.fromJson(Map<String, dynamic> json) =>
      LibraryUpdateConfigGlitch(
        concurrency: _read(
          json['concurrency'],
          libraryUpdateConcurrencyDefaultGlitch,
          libraryUpdateConcurrencyChoicesGlitch,
        ),
        perSource: _read(
          json['per_source'],
          libraryUpdatePerSourceDefaultGlitch,
          libraryUpdatePerSourceChoicesGlitch,
        ),
        hideToast: json['hide_toast'] == true,
      );

  Map<String, dynamic> toJson() => {
    'concurrency': concurrency,
    'per_source': perSource,
  };

  LibraryUpdateConfigGlitch copyWith({
    int? concurrency,
    int? perSource,
    bool? hideToast,
  }) => LibraryUpdateConfigGlitch(
    concurrency: concurrency ?? this.concurrency,
    perSource: perSource ?? this.perSource,
    hideToast: hideToast ?? this.hideToast,
  );

  @override
  bool operator ==(Object other) =>
      other is LibraryUpdateConfigGlitch &&
      other.concurrency == concurrency &&
      other.perSource == perSource &&
      other.hideToast == hideToast;

  @override
  int get hashCode => Object.hash(concurrency, perSource, hideToast);
}

class LibraryUpdateConfigStoreGlitch {
  LibraryUpdateConfigStoreGlitch(this.directory);

  final Future<Directory> Function() directory;
  static const fileName = 'glitch_library_update.json';

  Future<File> _file() async =>
      File('${(await directory()).path}${Platform.pathSeparator}$fileName');

  Future<LibraryUpdateConfigGlitch> load() async {
    try {
      final file = await _file();
      if (!await file.exists()) return LibraryUpdateConfigGlitch.defaults;
      final json = jsonDecode(await file.readAsString());
      return LibraryUpdateConfigGlitch.fromJson(json as Map<String, dynamic>);
    } catch (e) {
      AppLogger.log(
        'Library update: could not read config, using defaults: $e',
        logLevel: LogLevel.warning,
      );
      return LibraryUpdateConfigGlitch.defaults;
    }
  }

  Future<void> save(LibraryUpdateConfigGlitch config) async {
    final file = await _file();
    await writeJsonFileGlitch(file, {
      ...config.toJson(),
      'hide_toast': config.hideToast,
    });
  }
}

class LibraryUpdateConfigNotifierGlitch
    extends Notifier<LibraryUpdateConfigGlitch> {
  LibraryUpdateConfigNotifierGlitch([LibraryUpdateConfigStoreGlitch? store])
    : _store =
          store ??
          LibraryUpdateConfigStoreGlitch(getApplicationSupportDirectory);

  final LibraryUpdateConfigStoreGlitch _store;
  Future<void>? _loaded;
  final _writes = DbWriteQueue();

  @override
  LibraryUpdateConfigGlitch build() {
    _loaded = _store.load().then((c) {
      if (ref.mounted) state = c;
    });
    return LibraryUpdateConfigGlitch.defaults;
  }

  Future<void> get ready => _loaded ?? Future.value();

  Future<void> update(LibraryUpdateConfigGlitch config) =>
      _update((_) => config);

  Future<void> updateValues({
    int? concurrency,
    int? perSource,
    bool? hideToast,
  }) => _update(
    (current) => current.copyWith(
      concurrency: concurrency,
      perSource: perSource,
      hideToast: hideToast,
    ),
  );

  Future<void> _update(
    LibraryUpdateConfigGlitch Function(LibraryUpdateConfigGlitch) change,
  ) async {
    final result = _writes.run(() async {
      await ready;
      final config = change(state);
      await _store.save(config);
      if (ref.mounted) state = config;
    });
    await result;
  }
}

final libraryUpdateConfigGlitchProvider =
    NotifierProvider<
      LibraryUpdateConfigNotifierGlitch,
      LibraryUpdateConfigGlitch
    >(LibraryUpdateConfigNotifierGlitch.new);

Future<List<UpdateError>> runLibraryUpdateGlitch({
  required List<Manga> mangaList,
  required int concurrency,
  required Future<void> Function(Manga manga) update,
  required bool Function() cancelled,
  int perSource = libraryUpdatePerSourceDefaultGlitch,
  void Function(int done, int failed, int total)? onProgress,
  void Function(Manga manga)? onDone,
  String itemtype = 'manga',
}) async {
  final total = mangaList.length;
  final pending = List<Manga>.of(mangaList);
  final active = <int?, int>{};
  final failures = <UpdateError>[];
  final finished = Completer<void>();
  var running = 0;
  var done = 0;
  final limit = concurrency < 1 ? 1 : concurrency;
  final sourceLimit = perSource < 1 ? 1 : perSource;

  void pump() {
    while (running < limit && !cancelled()) {
      final index = pending.indexWhere(
        (m) => (active[m.sourceId] ?? 0) < sourceLimit,
      );
      if (index < 0) break;
      final manga = pending.removeAt(index);
      active[manga.sourceId] = (active[manga.sourceId] ?? 0) + 1;
      running++;
      update(manga)
          .then<void>((_) {})
          .catchError((Object e) {
            AppLogger.log(
              'Failed to update $itemtype:',
              logLevel: LogLevel.error,
            );
            AppLogger.log(e.toString(), logLevel: LogLevel.error);
            failures.add(
              UpdateError(
                mangaId: manga.id!,
                name: manga.name ?? 'Unknown $itemtype',
                error: e.toString(),
              ),
            );
          })
          .whenComplete(() {
            active[manga.sourceId] = (active[manga.sourceId] ?? 1) - 1;
            running--;
            done++;
            onDone?.call(manga);
            onProgress?.call(done, failures.length, total);
            pump();
          });
    }
    if (running == 0 && !finished.isCompleted) finished.complete();
  }

  pump();
  await finished.future;
  return failures;
}
