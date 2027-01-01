import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/utils/atomic_json.dart';
import 'package:path_provider/path_provider.dart';

class FileSettingGlitch<T> {
  FileSettingGlitch(String name, this.fallback, this.decode, [this.encode])
    : current = fallback,
      file = (() async =>
          File('${(await getApplicationSupportDirectory()).path}/$name'));

  final T fallback;
  final T Function(String text) decode;
  final Object? Function(T value)? encode;
  T current;
  Future<File> Function() file;
  Future<void>? _loading;

  Future<T> read() async {
    try {
      return decode(await (await file()).readAsString());
    } on FileSystemException {
      return fallback;
    } on FormatException {
      return fallback;
    }
  }

  Future<void> load() => _loading ??= reload();

  Future<void> reload() => _loading = read().then((value) => current = value);

  Future<T> save(T value) async {
    await writeJsonFileGlitch(await file(), encode?.call(value) ?? value);
    return current = value;
  }
}

bool decodeBoolFileGlitch(String text) => text == 'true';

mixin SerialWritesGlitch<T> on AsyncNotifier<T> {
  Future<void> _write = Future.value();

  Future<void> writeGlitch(Future<T> Function() write) async {
    await future;
    _write = _write.catchError((_) {}).then((_) async {
      final value = await write();
      if (ref.mounted) state = AsyncData(value);
    });
    await _write;
  }
}
