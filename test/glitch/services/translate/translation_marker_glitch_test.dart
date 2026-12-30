import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/glitch/repositories/page_translation_cache_glitch.dart';
import 'package:mangayomi/utils/extension_request.dart';
import 'package:mangayomi/glitch/services/translate/download_translate_glitch.dart';

void main() {
  test(
    'marker notifies only after a successful current generation write',
    () async {
      final root = await Directory.systemTemp.createTemp('marker');
      final previous = pageTranslationCacheGlitch;
      pageTranslationCacheGlitch = PageTranslationCacheGlitch(() async => root);
      addTearDown(() async {
        pageTranslationCacheGlitch.dispose();
        pageTranslationCacheGlitch = previous;
        await root.delete(recursive: true);
      });
      const owner = '1:2';
      final version = pageTranslationCacheGlitch.version(owner);
      final before = downloadTranslationMarkedGlitch.value;
      final marker = File(
        '${root.path}/glitch_translate/chapters-v2/${'a' * 32}',
      );
      await markDownloadTranslationGlitch(marker, owner, version);
      expect(await marker.exists(), isTrue);
      expect(downloadTranslationMarkedGlitch.value, before + 1);
      await pageTranslationCacheGlitch.clearAll(() async {});
      await expectLater(
        markDownloadTranslationGlitch(marker, owner, version),
        throwsA(isA<GlitchRequestCancelled>()),
      );
      expect(downloadTranslationMarkedGlitch.value, before + 1);
      final invalid = File('${root.path}/glitch_translate/invalid');
      await expectLater(
        markDownloadTranslationGlitch(
          invalid,
          owner,
          pageTranslationCacheGlitch.version(owner),
        ),
        throwsFormatException,
      );
      expect(downloadTranslationMarkedGlitch.value, before + 1);
    },
  );
}
