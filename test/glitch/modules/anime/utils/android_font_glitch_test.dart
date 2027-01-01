import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/modules/anime/utils/android_font_glitch.dart';

void main() {
  test('an existing font of the same size is not rewritten', () async {
    final dir = await Directory.systemTemp.createTemp('font');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/subfont.ttf');
    await writeIfChangedGlitch(file, [1, 2, 3]);
    await file.writeAsBytes([9, 9, 9]);
    await writeIfChangedGlitch(file, [1, 2, 3]);
    expect(await file.readAsBytes(), [9, 9, 9]);
    await writeIfChangedGlitch(file, [1, 2, 3, 4]);
    expect(await file.readAsBytes(), [1, 2, 3, 4]);
  });
}
