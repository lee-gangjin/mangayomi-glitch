import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../../eval/mihon/native_library_glitch.dart';

Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  if (Platform.isMacOS) {
    setUpAll(
      () => loadNativeLibraryGlitch(
        File('build/native_assets/macos/libsubsampling_scale_image_view.dylib')
            .absolute
            .path,
      ),
    );
  }
  await testMain();
}
