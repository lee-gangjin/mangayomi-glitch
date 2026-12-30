import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void isolatePlayerHarnessGlitch() {
  TestWidgetsFlutterBinding.ensureInitialized();
  for (final channel in [
    'plugins.it_nomads.com/flutter_secure_storage',
    'glitch/secure_storage',
  ]) {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          MethodChannel(channel),
          (_) async => throw StateError(
            'Native secret storage is forbidden in this harness',
          ),
        );
  }
  final library = Platform.environment['GLITCH_TEST_KEYCHAIN_LIBRARY'];
  if (Platform.environment['GLITCH_LIBMPV'] != null && library == null) {
    throw StateError('Native harness requires an isolated keychain');
  }
  if (library == null) return;
  final root = Platform.environment['HOME']!;
  expect(root, contains('glitch-translation-task_'));
  final dylib = DynamicLibrary.open(library);
  final path = '$root/fixture-$pid.keychain'.toNativeUtf8();
  try {
    expect(
      dylib.lookupFunction<
        Int32 Function(Pointer<Utf8>),
        int Function(Pointer<Utf8>)
      >('isolate_keychain')(path),
      0,
    );
  } finally {
    calloc.free(path);
  }
  addTearDown(
    () => expect(
      dylib.lookupFunction<Int32 Function(), int Function()>(
        'close_keychain',
      )(),
      0,
    ),
  );
}
