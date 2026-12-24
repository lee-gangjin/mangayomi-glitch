import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

bool excludeFromBackupGlitch(Directory directory) {
  if (!Platform.isIOS && !Platform.isMacOS) return false;
  final library = DynamicLibrary.process();
  final createUrl = library
      .lookupFunction<
        Pointer<Void> Function(Pointer<Void>, Pointer<Uint8>, Long, Uint8),
        Pointer<Void> Function(Pointer<Void>, Pointer<Uint8>, int, int)
      >('CFURLCreateFromFileSystemRepresentation');
  final setProperty = library
      .lookupFunction<
        Uint8 Function(
          Pointer<Void>,
          Pointer<Void>,
          Pointer<Void>,
          Pointer<Pointer<Void>>,
        ),
        int Function(
          Pointer<Void>,
          Pointer<Void>,
          Pointer<Void>,
          Pointer<Pointer<Void>>,
        )
      >('CFURLSetResourcePropertyForKey');
  final release = library
      .lookupFunction<
        Void Function(Pointer<Void>),
        void Function(Pointer<Void>)
      >('CFRelease');
  Pointer<Void> constant(String name) =>
      library.lookup<Pointer<Void>>(name).value;
  return using((arena) {
    final path = utf8.encode(directory.path);
    final bytes = arena<Uint8>(path.length);
    bytes.asTypedList(path.length).setAll(0, path);
    final url = createUrl(nullptr, bytes, path.length, 1);
    if (url == nullptr) return false;
    try {
      return setProperty(
            url,
            constant('kCFURLIsExcludedFromBackupKey'),
            constant('kCFBooleanTrue'),
            nullptr,
          ) !=
          0;
    } finally {
      release(url);
    }
  });
}
