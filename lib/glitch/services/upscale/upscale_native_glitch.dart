import 'dart:ffi';

import 'package:ffi/ffi.dart';
import 'package:mangayomi/glitch/utils/rust_library_glitch.dart';

typedef _RunNative = Int32 Function(
  Pointer<Utf8>,
  Pointer<Utf8>,
  Uint64,
  Int32,
  Pointer<Utf8>,
);
typedef _Run = int Function(
  Pointer<Utf8>,
  Pointer<Utf8>,
  int,
  int,
  Pointer<Utf8>,
);
typedef _CancelNative = Uint64 Function();
typedef _Cancel = int Function();
typedef _PauseNative = Void Function(Int32);
typedef _Pause = void Function(int);
typedef _SetMaxPixelsNative = Void Function(Uint64);
typedef _SetMaxPixels = void Function(int);

final _library = openRustLibraryGlitch();
final _cancel = _library.lookupFunction<_CancelNative, _Cancel>(
  'glitch_upscale_cancel',
);
final _pause = _library.lookupFunction<_PauseNative, _Pause>(
  'glitch_upscale_pause',
);
final _run = _library.lookupFunction<_RunNative, _Run>('glitch_upscale');
final _setMaxPixels = _library
    .lookupFunction<_SetMaxPixelsNative, _SetMaxPixels>(
      'glitch_upscale_set_max_pixels',
    );

int cancelUpscaleNativeGlitch() => _cancel();

void pauseUpscaleNativeGlitch(bool paused) => _pause(paused ? 1 : 0);

void setUpscaleMaxPixelsNativeGlitch(int maxPixels) =>
    _setMaxPixels(maxPixels < 0 ? 0 : maxPixels);

int upscaleFileGlitch((String, String, int, int, String) request) {
  final (source, target, generation, mode, directory) = request;
  final input = source.toNativeUtf8();
  final dest = target.toNativeUtf8();
  final models = directory.toNativeUtf8();
  try {
    return _run(input, dest, generation, mode, models);
  } finally {
    calloc.free(input);
    calloc.free(dest);
    calloc.free(models);
  }
}
