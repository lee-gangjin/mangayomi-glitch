import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/glitch/repositories/subtitle_translation_cache_glitch.dart';

void main() {
  test('concurrent updates merge, corrupt caches miss and retained entries are bounded', () async {
    final directory = Directory.systemTemp.createTempSync('subtitle-cache-');
    addTearDown(() => directory.delete(recursive: true));
    final cache = SubtitleTranslationCacheGlitch(() async => directory);
    final key = 'a' * 64;
    await Future.wait([
      cache.write(key, {'a': 'one'}),
      cache.write(key, {'b': 'two'}),
    ]);
    expect(await cache.read(key), {'a': 'one', 'b': 'two'});
    await cache.write(key, {for (var i = 0; i < 600; i++) '$i': 'value'});
    expect((await cache.read(key)).length, 512);
    final file = File(
      '${directory.path}/glitch_subtitle_translations_v1/$key.json',
    );
    await file.writeAsString('{broken');
    expect(await cache.read(key), isEmpty);
    await cache.write(key, {'recovered': 'yes'});
    expect(await cache.read(key), {'recovered': 'yes'});
    await expectLater(cache.write('../outside', {}), throwsFormatException);
  });
}
