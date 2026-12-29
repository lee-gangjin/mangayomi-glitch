import 'dart:ffi';
import 'dart:io';

DynamicLibrary openRustLibraryGlitch() {
  if (Platform.isWindows) return DynamicLibrary.open('rust_lib_mangayomi.dll');
  if (Platform.isAndroid || Platform.isLinux) {
    return DynamicLibrary.open('librust_lib_mangayomi.so');
  }
  return DynamicLibrary.process();
}
