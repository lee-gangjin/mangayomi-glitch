import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/glitch/services/apple_intelligence_glitch.dart';
import 'package:mangayomi/glitch/services/isolate_service_glitch.dart';
import 'package:mangayomi/glitch/services/translate/novel_translate_glitch.dart';
import 'package:mangayomi/glitch/services/translate/ai_api_glitch.dart';
import 'package:mangayomi/glitch/services/translate/page_translate_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/app_settings_glitch.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('glitch/apple_intelligence');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  for (final provider in [
    appleIntelligenceGlitch,
    ...retiredTranslatorsGlitch.keys,
  ]) {
    test(
      'retired $provider cannot generate manga, novel or summary in background',
      () async {
        var nativeCalls = 0;
        for (final target in [
          channel,
          const MethodChannel('glitch/device_generation'),
        ]) {
          messenger.setMockMethodCallHandler(target, (_) async {
            nativeCalls++;
            return '{}';
          });
          addTearDown(() => messenger.setMockMethodCallHandler(target, null));
        }
        var httpCalls = 0;
        final originalClient = aiApiClientGlitch;
        aiApiClientGlitch = () {
          httpCalls++;
          throw StateError('No fallback allowed');
        };
        addTearDown(() => aiApiClientGlitch = originalClient);
        final directory = await Directory.systemTemp.createTemp(
          'apple-disabled-',
        );
        final oldFile = aiApiSettingGlitch.file;
        final oldSetting = aiApiSettingGlitch.current;
        aiApiSettingGlitch.file = () async =>
            File('${directory.path}/settings');
        addTearDown(() async {
          aiApiSettingGlitch.file = oldFile;
          aiApiSettingGlitch.current = oldSetting;
          await directory.delete(recursive: true);
        });
        await aiApiSettingGlitch.reload();
        final unavailable = throwsA(
          provider == appleIntelligenceGlitch
              ? isA<AppleIntelligenceErrorGlitch>().having(
                  (e) => e.code,
                  'code',
                  'unavailable',
                )
              : isA<HttpException>().having(
                  (e) => e.message,
                  'message',
                  'device_translation_unavailable',
                ),
        );
        for (final novel in [false, true]) {
          for (final compatible in [false, true]) {
            await expectLater(
              aiApiTranslateGlitch(
                provider,
                ['Synthetic passage.'],
                key: '',
                model: '',
                source: 'en',
                target: 'ko',
                instructions: '',
                novel: novel,
                compatible: compatible,
              ),
              unavailable,
            );
          }
        }
        await expectLater(
          translateNovelHtmlGlitch(
            '<p>Synthetic passage.</p>',
            url: '',
            token: '',
            source: 'en',
            target: 'ko',
            translator: provider,
            cancellation: GlitchRequestCancellation(),
          ),
          unavailable,
        );
        expect(nativeCalls, 0);
        expect(httpCalls, 0);
      },
    );
  }
  test('Apple prompt revision invalidates only Apple translation scopes', () {
    const setting = AiApiSettingGlitch();
    final apple = jsonDecode(
      aiApiTranslateContextGlitch(setting, appleIntelligenceGlitch, 'style'),
    ) as List;
    expect(apple.last, 1);
    expect(apple[apple.length - 2], Platform.operatingSystemVersion);
    expect(
      jsonDecode(aiApiTranslateContextGlitch(setting, 'openai', 'style')),
      hasLength(3),
    );
    expect(
      aiApiTranslateContextGlitch(setting, appleIntelligenceGlitch, 'style'),
      isNot(
        aiApiTranslateContextGlitch(
          setting,
          appleIntelligenceGlitch,
          'other style',
        ),
      ),
    );
  });

  for (final provider in [
    appleIntelligenceGlitch,
    ...retiredTranslatorsGlitch.keys,
  ]) {
    test(
      '$provider survives storage and sync without credentials or fallback',
      () async {
        final value = PageTranslateSettingGlitch(translator: provider);
        expect(
          PageTranslateSettingGlitch.fromJson(value.toFileJson()).translator,
          provider,
        );
        expect(
          const PageTranslateSettingGlitch().mergeLocalGlitch(value).translator,
          provider,
        );
        expect(value.toFileJson().containsKey('availability'), false);
        final cache = jsonDecode(
          aiApiTranslateContextGlitch(const AiApiSettingGlitch(), provider, ''),
        );
        expect(cache[0], provider);
        if (provider != appleIntelligenceGlitch) {
          expect(cache[1], retiredTranslatorsGlitch[provider]);
          expect(
            cache.last,
            startsWith(Platform.isAndroid ? 'llama-1579b025:' : 'mlx-3.33.0:'),
          );
        }
        expect(aiApiProvidersGlitch, [
          'openai',
          'claude',
          aiApiCompatibleGlitch,
        ]);
        expect(
          const AiApiSettingGlitch(compatibleUrl: 'https://example.com')
              .endpoint(provider),
          isNull,
        );
        expect(await AiApiKeysGlitch.read(provider), '');
        expect(
          validLiveSyncSettingGlitch(
            'client.page_translate_translator',
            provider,
          ),
          true,
        );
      },
    );
  }
}
