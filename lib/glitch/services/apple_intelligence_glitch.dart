import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:mangayomi/glitch/services/isolate_service_glitch.dart';

const appleIntelligenceGlitch = 'apple_intelligence';
bool get appleIntelligencePlatformGlitch => Platform.isIOS || Platform.isMacOS;

class AppleIntelligenceErrorGlitch implements Exception {
  const AppleIntelligenceErrorGlitch(this.code, [this.diagnostic = const {}]);
  final String code;
  final Map<String, Object> diagnostic;

  factory AppleIntelligenceErrorGlitch.fromPlatform(PlatformException error) {
    final details = error.details;
    return AppleIntelligenceErrorGlitch(error.code, {
      if (details is Map)
        for (final key in [
          'mode',
          'stage',
          'os',
          'contextTokens',
          'reservedTokens',
          'instructionsTokens',
          'inputTokens',
        ])
          if (switch (key) {
            'mode' => details[key] == 'plain',
            'stage' => [
              'availability',
              'preflight',
              'generate',
            ].contains(details[key]),
            'os' =>
              details[key] is String &&
                  RegExp(r'^\d{1,3}\.\d{1,3}\.\d{1,3}$')
                      .hasMatch(details[key] as String),
            _ => details[key] is int && (details[key] as int) >= 0,
          })
            key: details[key] as Object,
    });
  }

  @override
  String toString() =>
      'Apple Intelligence: $code${diagnostic.isEmpty ? '' : ' $diagnostic'}';
}

class AppleIntelligenceGlitch {
  static const _channel = MethodChannel('glitch/apple_intelligence');

  static Future<String> availability({
    List<String> languages = const [],
  }) async {
    if (!appleIntelligencePlatformGlitch) return 'unsupported';
    try {
      return await _channel.invokeMethod<String>('availability', {
            'languages': languages,
          }) ??
          'unavailable';
    } on MissingPluginException {
      return 'unsupported';
    }
  }

  static Future<String> generate({
    required String instructions,
    required String input,
    List<String> languages = const [],
    Duration timeout = const Duration(minutes: 3),
    GlitchRequestCancellation? cancellation,
  }) async {
    cancellation?.throwIfCancelled();
    if (!appleIntelligencePlatformGlitch) {
      throw const AppleIntelligenceErrorGlitch('unsupported');
    }
    final id = List.generate(
      16,
      (_) => _random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    final pending = _channel.invokeMethod<String>('generate', {
      'id': id,
      'instructions': instructions,
      'input': input,
      'languages': languages,
    });
    Future<void> cancel() async {
      try {
        await _channel.invokeMethod<void>('cancel', {'id': id});
      } on PlatformException {
        return;
      } on MissingPluginException {
        return;
      }
    }

    final cancelled = Completer<String>();
    final completed = Future.any([pending, cancelled.future]);
    final remove = cancellation?.listen(() {
      cancelled.completeError(const GlitchRequestCancelled());
      unawaited(cancel());
    });
    try {
      final result = await completed.timeout(
        timeout,
        onTimeout: () {
          unawaited(cancel());
          throw const AppleIntelligenceErrorGlitch('timeout');
        },
      );
      cancellation?.throwIfCancelled();
      if (result == null || result.trim().isEmpty) {
        throw const AppleIntelligenceErrorGlitch('invalid_output');
      }
      return result;
    } on MissingPluginException {
      throw const AppleIntelligenceErrorGlitch('unsupported');
    } on PlatformException catch (error) {
      cancellation?.throwIfCancelled();
      if (error.code == 'cancelled') throw const GlitchRequestCancelled();
      throw AppleIntelligenceErrorGlitch.fromPlatform(error);
    } finally {
      remove?.call();
    }
  }

  static final _random = Random.secure();
}
