import 'dart:io';

import 'package:mangayomi/services/upscale/upscale_engine_glitch.dart';

class CastUpscaleGlitch {
  CastUpscaleGlitch(this.mode);
  final int mode;
  final _jobs = <UpscaleJobGlitch>{};
  final _files = <String, Future<File>>{};
  bool _closed = false;

  Future<File> resolve(File source) {
    if (_closed) throw StateError('cast_cancelled');
    if (mode == 0) return Future.value(source);
    return _files
        .putIfAbsent(source.path, () async {
          final job = UpscaleJobGlitch();
          _jobs.add(job);
          try {
            final output = await UpscaleEngineGlitch.instance.run(
              job,
              source.path,
              mode,
            );
            if (_closed) throw StateError('cast_cancelled');
            return output == null ? source : File(output);
          } finally {
            UpscaleEngineGlitch.instance.cancel(job);
            _jobs.remove(job);
          }
        })
        .then((file) async {
          if (await file.exists()) return file;
          _files.remove(source.path);
          return resolve(source);
        });
  }

  void close() {
    _closed = true;
    for (final job in _jobs) {
      UpscaleEngineGlitch.instance.cancel(job);
    }
    _jobs.clear();
    _files.clear();
  }
}
