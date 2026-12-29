import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:flutter_test/flutter_test.dart';

/// Makes the symbols of [library] visible to the whole process, as in the app.
void loadNativeLibraryGlitch(String library) {
  final path = library.toNativeUtf8();
  final open = DynamicLibrary.process()
      .lookupFunction<
        Pointer<Void> Function(Pointer<Utf8>, Int32),
        Pointer<Void> Function(Pointer<Utf8>, int)
      >('dlopen');
  // RTLD_NOW | RTLD_GLOBAL
  expect(open(path, Platform.isMacOS ? 10 : 0x102), isNot(nullptr));
  malloc.free(path);
}
