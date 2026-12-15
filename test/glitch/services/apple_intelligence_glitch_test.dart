import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/glitch/services/apple_intelligence_glitch.dart';
import 'package:mangayomi/glitch/services/isolate_service_glitch.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('glitch/apple_intelligence');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test('diagnostics keep only safe mode, stage, OS and token counts', () {
    final error = AppleIntelligenceErrorGlitch.fromPlatform(
      PlatformException(
        code: 'guardrail',
        message: 'private source',
        details: {
          'mode': 'plain',
          'stage': 'generate',
          'os': '27.2.1',
          'inputTokens': 20,
          'instructionsTokens': 40,
          'contextTokens': 8192,
          'reservedTokens': 1024,
          'rawmetadata': 'private source',
          'debugDescription': 'private key',
          'guardrailDirection': 'input',
        },
      ),
    );
    expect(error.code, 'guardrail');
    expect(error.diagnostic, hasLength(7));
    expect(error.diagnostic['inputTokens'], 20);
    expect(error.toString(), isNot(contains('private')));
    expect(error.toString(), isNot(contains('guardrailDirection')));
    expect(
      AppleIntelligenceErrorGlitch.fromPlatform(
        PlatformException(
          code: 'guardrail',
          details: {
            'mode': 'private source',
            'stage': 'input',
            'os': 'private source',
            'inputTokens': 'private source',
            'contextTokens': -1,
          },
        ),
      ).diagnostic,
      isEmpty,
    );
  });

  test(
    'unsupported platforms fail without invoking native generation',
    () async {
      if (Platform.isMacOS || Platform.isIOS) return;
      messenger.setMockMethodCallHandler(
        channel,
        (_) async => fail('native call'),
      );
      expect(await AppleIntelligenceGlitch.availability(), 'unsupported');
      await expectLater(
        AppleIntelligenceGlitch.generate(instructions: '', input: 'text'),
        throwsA(
          isA<AppleIntelligenceErrorGlitch>().having(
            (e) => e.code,
            'code',
            'unsupported',
          ),
        ),
      );
    },
  );

  group('Apple channel', skip: !Platform.isMacOS && !Platform.isIOS, () {
    test(
      'availability is refreshed and instructions stay separate from input',
      () async {
        var status = 'model_not_ready';
        messenger.setMockMethodCallHandler(channel, (call) async {
          if (call.method == 'availability') return status;
          expect(call.arguments['instructions'], 'Summarize');
          expect(call.arguments['input'], 'Synthetic text');
          expect(call.arguments['languages'], ['en']);
          return 'A summary';
        });
        expect(await AppleIntelligenceGlitch.availability(), 'model_not_ready');
        status = 'available';
        expect(await AppleIntelligenceGlitch.availability(), 'available');
        expect(
          await AppleIntelligenceGlitch.generate(
            instructions: 'Summarize',
            input: 'Synthetic text',
            languages: ['en'],
          ),
          'A summary',
        );
      },
    );

    test('cancellation only cancels its own request and returns before native completion', () async {
      final requests = <String>[];
      final cancelled = <String>[];
      final pending = <String, Completer<String>>{};
      messenger.setMockMethodCallHandler(channel, (call) async {
        final id = call.arguments['id'] as String;
        if (call.method == 'cancel') {
          cancelled.add(id);
          return null;
        }
        requests.add(id);
        return (pending[id] = Completer<String>()).future;
      });
      final token = GlitchRequestCancellation();
      final first = AppleIntelligenceGlitch.generate(
        instructions: '',
        input: 'one',
        cancellation: token,
      );
      final second = AppleIntelligenceGlitch.generate(
        instructions: '',
        input: 'two',
      );
      final check = expectLater(first, throwsA(isA<GlitchRequestCancelled>()));
      await Future<void>.delayed(Duration.zero);
      token.cancel();
      await check;
      await Future<void>.delayed(Duration.zero);
      expect(cancelled, [requests.first]);
      pending[requests.last]!.complete('two');
      expect(await second, 'two');
      pending[requests.first]!.complete('late output');
    });

    test('timeout cancels native task and error codes survive', () async {
      var cancelled = false;
      final pending = Completer<String>();
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'cancel') {
          cancelled = true;
          return null;
        }
        return pending.future;
      });
      await expectLater(
        AppleIntelligenceGlitch.generate(
          instructions: '',
          input: 'test',
          timeout: const Duration(milliseconds: 10),
        ),
        throwsA(
          isA<AppleIntelligenceErrorGlitch>().having(
            (e) => e.code,
            'code',
            'timeout',
          ),
        ),
      );
      await Future<void>.delayed(Duration.zero);
      expect(cancelled, true);
      pending.complete('late');
      for (final code in [
        'refusal',
        'guardrail',
        'context_budget',
        'model_not_ready',
        'unsupported_language',
      ]) {
        messenger.setMockMethodCallHandler(
          channel,
          (_) async => throw PlatformException(code: code),
        );
        await expectLater(
          AppleIntelligenceGlitch.generate(instructions: '', input: 'test'),
          throwsA(
            isA<AppleIntelligenceErrorGlitch>().having(
              (e) => e.code,
              'code',
              code,
            ),
          ),
        );
      }
    });
  });
}
