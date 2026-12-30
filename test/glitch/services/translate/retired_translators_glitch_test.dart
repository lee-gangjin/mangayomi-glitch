import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/glitch/services/isolate_service_glitch.dart';
import 'package:mangayomi/glitch/services/translate/novel_translate_glitch.dart';
import 'package:mangayomi/glitch/services/translate/ai_api_glitch.dart';
import 'package:mangayomi/glitch/services/translate/page_translate_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/app_settings_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/title_settings_glitch.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('glitch/apple_intelligence');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test(
    'legacy Apple selection stays local and cannot enable summaries',
    () async {
      const legacy = 'apple_intelligence';
      final value = PageTranslateSettingGlitch.fromJson({
        'translator': legacy,
        'assistant': true,
        'ocr': 'assistant:nova',
        'enabled': true,
        'consistencySummary': true,
      });
      expect(value.platformTranslator, isTrue);
      expect(value.useAssistant, isFalse);
      expect(value.cloudTranslator, isFalse);
      expect(value.effectiveConsistencySummary, isFalse);
      expect(value.toFileJson()['consistencySummary'], isTrue);
      expect(
        value.translator,
        appleTranslationPlatformGlitch ? 'platform' : legacy,
      );
      expect(
        const PageTranslateSettingGlitch()
            .copyWith(translator: legacy)
            .translator,
        value.translator,
      );
      expect(
        const PageTranslateSettingGlitch().mergeLocalGlitch(value).translator,
        value.translator,
      );
      expect(
        validLiveSyncSettingGlitch('client.page_translate_translator', legacy),
        isTrue,
      );
      expect(
        validTitleSettingGlitch(
          titleSettingKeyGlitch('client.title_translate', 'source', 'title'),
          {
            'source_key': 'source',
            'url': 'title',
            'value': {
              'ocr': value.ocr,
              'translator': legacy,
              'compatible': false,
              'consistencySummary': true,
            },
          },
        ),
        isTrue,
      );
      expect(await AiApiKeysGlitch.read(legacy), '');
      expect(
        const AiApiSettingGlitch(compatibleUrl: 'https://example.com')
            .endpoint(legacy),
        isNull,
      );
      final container = ProviderContainer(
        overrides: [
          appleDefaultTranslationProviderGlitch.overrideWith(
            (_) async => false,
          ),
        ],
      );
      addTearDown(container.dispose);
      expect(await value.supportsNovelAndDownloads(container), isFalse);
    },
  );

  for (final provider in [
    ...retiredTranslatorsGlitch.keys,
    'apple_intelligence',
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
          isA<HttpException>().having(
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
  for (final provider in retiredTranslatorsGlitch.keys) {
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
        expect(cache[1], retiredTranslatorsGlitch[provider]);
        expect(
          cache.last,
          startsWith(Platform.isAndroid ? 'llama-1579b025:' : 'mlx-3.33.0:'),
        );
        expect(aiApiProvidersGlitch, [
          'openai',
          'claude',
          'gemini',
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
