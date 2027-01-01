import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:mangayomi/utils/atomic_json.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/repositories/db_write_queue.dart';
import 'package:mangayomi/services/upscale/upscale_native_glitch.dart';
import 'package:mangayomi/utils/log/logger.dart';
import 'package:path_provider/path_provider.dart';

const int upscaleMaxPixelsDefaultGlitch = 2000000;
const int upscaleMaxPixelsMinGlitch = 250000;
const int upscaleMaxPixelsMaxGlitch = 64000000;

int clampUpscaleMaxPixelsGlitch(int value) =>
    value.clamp(upscaleMaxPixelsMinGlitch, upscaleMaxPixelsMaxGlitch);

class UpscaleLimitStoreGlitch {
  UpscaleLimitStoreGlitch(this.directory);

  final Future<Directory> Function() directory;
  static const fileName = 'glitch_upscale_limit.json';

  Future<File> _file() async =>
      File('${(await directory()).path}${Platform.pathSeparator}$fileName');

  Future<int> load() async {
    try {
      final file = await _file();
      if (!await file.exists()) return upscaleMaxPixelsDefaultGlitch;
      final json = jsonDecode(await file.readAsString());
      final value = (json as Map<String, dynamic>)['max_pixels'];
      if (value is! int) return upscaleMaxPixelsDefaultGlitch;
      return clampUpscaleMaxPixelsGlitch(value);
    } catch (e) {
      AppLogger.log(
        'Upscale limit: could not read config, using default: $e',
        logLevel: LogLevel.warning,
      );
      return upscaleMaxPixelsDefaultGlitch;
    }
  }

  Future<void> save(int maxPixels) async {
    final file = await _file();
    await writeJsonFileGlitch(file, {'max_pixels': maxPixels});
  }
}

class UpscaleLimitGlitch {
  UpscaleLimitGlitch._();

  static int current = upscaleMaxPixelsDefaultGlitch;
  static Future<void>? _loading;

  static void apply(int maxPixels) {
    current = maxPixels;
    try {
      setUpscaleMaxPixelsNativeGlitch(maxPixels);
    } catch (_) {}
  }

  static Future<void> load([UpscaleLimitStoreGlitch? store]) => _loading ??=
      (store ?? UpscaleLimitStoreGlitch(getApplicationSupportDirectory))
          .load()
          .then(apply);
}

class UpscaleLimitNotifierGlitch extends Notifier<int> {
  UpscaleLimitNotifierGlitch([UpscaleLimitStoreGlitch? store])
    : _store = store ?? UpscaleLimitStoreGlitch(getApplicationSupportDirectory);

  final UpscaleLimitStoreGlitch _store;
  Future<void>? _loaded;
  final _writes = DbWriteQueue();

  @override
  int build() {
    _loaded = _store.load().then((value) {
      UpscaleLimitGlitch.apply(value);
      if (ref.mounted) state = value;
    });
    return UpscaleLimitGlitch.current;
  }

  Future<void> get ready => _loaded ?? Future.value();

  Future<void> set(int maxPixels) async {
    final value = clampUpscaleMaxPixelsGlitch(maxPixels);
    final result = _writes.run(() async {
      await ready;
      await _store.save(value);
      UpscaleLimitGlitch.apply(value);
      if (ref.mounted) state = value;
    });
    await result;
  }
}

final upscaleLimitGlitchProvider =
    NotifierProvider<UpscaleLimitNotifierGlitch, int>(
      UpscaleLimitNotifierGlitch.new,
    );

String formatPixelsGlitch(int pixels) {
  final digits = pixels.toString();
  final buffer = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) buffer.write(',');
    buffer.write(digits[i]);
  }
  return buffer.toString();
}
