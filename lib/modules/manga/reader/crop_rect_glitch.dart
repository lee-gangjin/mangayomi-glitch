import 'dart:ffi';
import 'dart:isolate';
import 'dart:ui';

import 'package:ffi/ffi.dart';
import 'package:mangayomi/modules/manga/reader/subsampling_scale_image_view/src/ffi_image_decoder.dart';

final _cropsGlitch = <String, Future<List<int>?>>{};

Future<Rect?> cropRectGlitch(String path, {bool normalized = true}) async {
  if (_cropsGlitch.length >= 64 && !_cropsGlitch.containsKey(path)) {
    _cropsGlitch.remove(_cropsGlitch.keys.first);
  }
  final out = await (_cropsGlitch[path] ??= Isolate.run(() => _crop(path)));
  if (out == null) return null;
  final fullW = out[4], fullH = out[5];
  return Rect.fromLTWH(
    out[0] / (normalized ? fullW : 1),
    out[1] / (normalized ? fullH : 1),
    out[2] / (normalized ? fullW : 1),
    out[3] / (normalized ? fullH : 1),
  );
}

List<int>? _crop(String path) {
  final dylib = FfiImageDecoder.dylib;
  final init = dylib
      .lookupFunction<
        Pointer<Opaque> Function(
          Pointer<Utf8>,
          Bool,
          Pointer<Int32>,
          Pointer<Int32>,
        ),
        Pointer<Opaque> Function(
          Pointer<Utf8>,
          bool,
          Pointer<Int32>,
          Pointer<Int32>,
        )
      >('init_decoder');
  final crop = dylib
      .lookupFunction<
        Void Function(Pointer<Opaque>, Pointer<Int32>),
        void Function(Pointer<Opaque>, Pointer<Int32>)
      >('glitch_crop_rect');
  final free = dylib
      .lookupFunction<
        Void Function(Pointer<Opaque>),
        void Function(Pointer<Opaque>)
      >('free_decoder');
  final pathPtr = path.toNativeUtf8();
  final size = calloc<Int32>(2);
  final out = calloc<Int32>(6);
  try {
    final ctx = init(pathPtr, true, size, size + 1);
    if (ctx.address == 0) return null;
    crop(ctx, out);
    free(ctx);
    if (out[2] <= 0 || out[3] <= 0 || out[4] <= 0 || out[5] <= 0) return null;
    return [for (var i = 0; i < 6; i++) out[i]];
  } finally {
    calloc.free(pathPtr);
    calloc.free(size);
    calloc.free(out);
  }
}
