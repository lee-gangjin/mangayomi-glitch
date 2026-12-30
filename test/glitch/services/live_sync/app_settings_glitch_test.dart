import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/glitch/services/live_sync/app_settings_glitch.dart';

void main() {
  test(
    'anime instructions use the AI API group with bounded plain settings',
    () {
      expect(liveSyncSettingGroupGlitch('client.anime_instructions'), 'ai_api');
      for (final text in ['', 'anime rules', 'a' * 16384]) {
        expect(
          validLiveSyncSettingGlitch('client.anime_instructions', text),
          isTrue,
        );
      }
      for (final value in [
        null,
        7,
        {'key': 'secret'},
        'a' * 16385,
      ]) {
        expect(
          validLiveSyncSettingGlitch('client.anime_instructions', value),
          isFalse,
        );
      }
    },
  );
  test('every local manga upscale mode passes the live sync validator', () {
    for (final mode in [
      'off',
      'waifu2x',
      'anime4k',
      'realcugan',
      'realesrgan',
      'mangajanai',
      'illustrationjanai',
      'janaiSpan',
    ]) {
      expect(
        validLiveSyncSettingGlitch('manga_upscale', mode),
        isTrue,
        reason: mode,
      );
    }
    expect(validLiveSyncSettingGlitch('manga_upscale', 'remote'), isFalse);
    expect(validLiveSyncSettingGlitch('manga_upscale', 8), isFalse);
  });
}
