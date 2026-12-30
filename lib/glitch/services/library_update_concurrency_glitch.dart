import 'package:mangayomi/utils/log/logger.dart';

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:mangayomi/glitch/services/atomic_json_glitch.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/repositories/db_write_queue.dart';
import 'package:path_provider/path_provider.dart';

export 'package:mangayomi/services/library_updater.dart'
    show runLibraryUpdateGlitch;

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
    this.refreshOnOpen = false,
    this.smartUpdate = false,
    this.smartSkipFinished = false,
  });

  final int concurrency;

  final int perSource;

  final bool hideToast;

  final bool refreshOnOpen;

  final bool smartUpdate;

  final bool smartSkipFinished;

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
        refreshOnOpen: json['refresh_on_open'] == true,
        smartUpdate: json['smart_update'] == true,
        smartSkipFinished: json['smart_skip_finished'] == true,
      );

  Map<String, dynamic> toJson() => {
    'concurrency': concurrency,
    'per_source': perSource,
  };

  LibraryUpdateConfigGlitch copyWith({
    int? concurrency,
    int? perSource,
    bool? hideToast,
    bool? refreshOnOpen,
    bool? smartUpdate,
    bool? smartSkipFinished,
  }) => LibraryUpdateConfigGlitch(
    concurrency: concurrency ?? this.concurrency,
    perSource: perSource ?? this.perSource,
    hideToast: hideToast ?? this.hideToast,
    refreshOnOpen: refreshOnOpen ?? this.refreshOnOpen,
    smartUpdate: smartUpdate ?? this.smartUpdate,
    smartSkipFinished: smartSkipFinished ?? this.smartSkipFinished,
  );

  @override
  bool operator ==(Object other) =>
      other is LibraryUpdateConfigGlitch &&
      other.concurrency == concurrency &&
      other.perSource == perSource &&
      other.hideToast == hideToast &&
      other.refreshOnOpen == refreshOnOpen &&
      other.smartUpdate == smartUpdate &&
      other.smartSkipFinished == smartSkipFinished;

  @override
  int get hashCode => Object.hash(
    concurrency,
    perSource,
    hideToast,
    refreshOnOpen,
    smartUpdate,
    smartSkipFinished,
  );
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
      'refresh_on_open': config.refreshOnOpen,
      'smart_update': config.smartUpdate,
      'smart_skip_finished': config.smartSkipFinished,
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
    bool? refreshOnOpen,
    bool? smartUpdate,
    bool? smartSkipFinished,
  }) => _update(
    (current) => current.copyWith(
      concurrency: concurrency,
      perSource: perSource,
      hideToast: hideToast,
      refreshOnOpen: refreshOnOpen,
      smartUpdate: smartUpdate,
      smartSkipFinished: smartSkipFinished,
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
