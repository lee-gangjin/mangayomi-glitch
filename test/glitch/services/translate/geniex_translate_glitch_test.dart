import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/glitch/services/translate/geniex_translate_glitch.dart';

void main() {
  test('model metadata constants are well-formed', () {
    expect(geniexModelFileGlitch, endsWith('.gguf'));
    expect(geniexModelUrlGlitch, startsWith('https://'));
    expect(geniexModelSizeGlitch, greaterThan(0));
    expect(geniexModelSha256Glitch.length, 64);
  });

  test('non-Android platforms report unsupported and not installed', () async {
    if (Platform.isAndroid) return;
    expect(geniexTranslatePlatformGlitch, isFalse);
    expect(await geniexModelInstalledGlitch(), isFalse);
    expect(await geniexSupportedGlitch(), isFalse);
  });
}
