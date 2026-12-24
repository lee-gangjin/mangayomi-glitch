import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/glitch/services/upscale/model_catalog_glitch.dart';
import 'package:mangayomi/glitch/services/upscale/model_store_glitch.dart';

void main() {
  test('published packages preserve current two-times weights without QNN duplication', () {
    final legacy = jsonDecode(
      File('tool/upscale_models_v1_glitch.json').readAsStringSync(),
    ) as Map;
    expect(upscaleModelRevisionGlitch, 1);
    expect(upscaleModelCatalogGlitch.length, 12);
    final android = UpscaleModelStoreGlitch(platform: 'android');
    addTearDown(android.dispose);
    expect(android.spec(1), legacy['desktop-1']);
    for (final entry in upscaleModelCatalogGlitch.entries) {
      if (!legacy.containsKey(entry.key)) continue;
      final files = entry.value['files'] as Map;
      final previous = legacy[entry.key]['files'] as Map;
      expect(files['LICENSE.txt'], previous['LICENSE.txt']);
      for (final file in files.entries) {
        expect(
          file.value,
          previous[file.key],
          reason: '${entry.key}/${file.key}',
        );
        if (entry.key.startsWith('desktop-')) {
          expect(file.key, isNot(startsWith('neural/')));
        }
      }
    }
    expect(
      File('pubspec.yaml').readAsStringSync(),
      isNot(contains('assets/coreml_glitch/')),
    );
    for (final name in ['upscale_glitch', 'upscale_gpu_glitch']) {
      final source = File('rust/src/$name.rs')
          .readAsStringSync()
          .split('#[cfg(test)]')
          .first;
      expect(source, isNot(contains('include_bytes!')));
      expect(source, isNot(contains('include_str!')));
    }
  });
}
