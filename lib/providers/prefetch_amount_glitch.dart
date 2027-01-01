import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/utils/atomic_json.dart';
import 'package:mangayomi/services/file_setting_glitch.dart';
import 'package:path_provider/path_provider.dart';

class PrefetchAmountNotifierGlitch extends AsyncNotifier<int>
    with SerialWritesGlitch<int> {
  PrefetchAmountNotifierGlitch(this.fileName, this.fallback);
  final String fileName;
  final int fallback;
  Future<File> _file() async =>
      File('${(await getApplicationSupportDirectory()).path}/$fileName');

  @override
  Future<int> build() async {
    try {
      final value = int.tryParse(await (await _file()).readAsString());
      return value != null && value >= 0 && value <= 10 ? value : fallback;
    } on FileSystemException {
      return fallback;
    }
  }

  Future<void> set(int value) async {
    RangeError.checkValueInInterval(value, 0, 10, 'value');
    await writeGlitch(() async {
      await writeJsonFileGlitch(await _file(), value);
      return value;
    });
  }
}
