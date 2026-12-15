import 'package:flutter/foundation.dart';
import 'package:crypto/crypto.dart';
import 'package:path_provider/path_provider.dart';
import 'package:mangayomi/glitch/services/atomic_json_glitch.dart';

import 'dart:convert';
import 'dart:io';

import 'package:mangayomi/glitch/services/isolate_service_glitch.dart';
import 'package:mangayomi/glitch/services/translate/assistant_client_glitch.dart';
import 'package:mangayomi/glitch/services/translate/page_context_glitch.dart';

final assistantModelChangedGlitch = ValueNotifier<int>(0);
(String, String, DateTime, Future<Map<String, dynamic>>)? _health;
(String, String, Map<String, dynamic>)? _lastHealth;
Map<String, dynamic> cachedAssistantContextHealthGlitch(
  String url,
  String token,
) => _lastHealth?.$1 == url && _lastHealth?.$2 == token ? _lastHealth!.$3 : {};

void resetAssistantContextHealthGlitch() {
  _health = null;
  _lastHealth = null;
}

Future<Map<String, dynamic>> assistantContextHealthGlitch(
  String url,
  String token,
) {
  final prior = _health;
  if (prior != null &&
      prior.$1 == url &&
      prior.$2 == token &&
      DateTime.now().difference(prior.$3) < const Duration(seconds: 60)) {
    return prior.$4;
  }
  final result = _readHealth(url, token);
  _health = (url, token, DateTime.now(), result);
  return result;
}

Future<File> _identityFile(String url, String token) async {
  final id = sha256.convert(utf8.encode(jsonEncode([url.trim(), token])));
  return File(
    '${(await getApplicationSupportDirectory()).path}/glitch_translate/assistant-$id.json',
  );
}

Future<Map<String, dynamic>> assistantCacheHealthGlitch(
  String url,
  String token,
) async {
  final cached = cachedAssistantContextHealthGlitch(url, token);
  if (cached.isNotEmpty) return cached;
  try {
    final file = await _identityFile(url, token);
    final value = jsonDecode(await file.readAsString());
    if (value is Map<String, dynamic> && value['translate_model'] is String) {
      return value;
    }
  } catch (_) {}
  return {};
}

Future<Map<String, dynamic>> _readHealth(String url, String token) async {
  try {
    final body = await assistantHealthGlitch(
      url,
      token,
      timeout: const Duration(seconds: 3),
    );
    if (body['ok'] != true) return {};
    final previous = cachedAssistantContextHealthGlitch(url, token);
    _lastHealth = (url, token, body);
    if (previous['translate_model'] != body['translate_model'] ||
        assistantExplicitContextGlitch(previous) !=
            assistantExplicitContextGlitch(body) ||
        assistantSummaryModelGlitch(previous) !=
            assistantSummaryModelGlitch(body)) {
      assistantModelChangedGlitch.value++;
    }
    try {
      await writeJsonFileGlitch(await _identityFile(url, token), {
        for (final field in const [
          'translate_model',
          'translate_context_policies',
          'translate_context_snapshot_versions',
          'translate_context_summary',
        ])
          field: body[field],
      });
    } catch (_) {}
    return body;
  } catch (_) {
    return {};
  }
}

bool assistantExplicitContextGlitch(Map<String, dynamic> health) =>
    health['translate_context_policies'] is List &&
    (health['translate_context_policies'] as List).contains(
      'explicit_previous_v1',
    );

String? assistantSummaryModelGlitch(Map<String, dynamic> health) {
  final value = health['translate_context_summary'];
  return assistantExplicitContextGlitch(health) &&
          health['translate_context_snapshot_versions'] is List &&
          (health['translate_context_snapshot_versions'] as List).contains(
            pageSnapshotVersionGlitch,
          ) &&
          value is Map &&
          value['version'] == pageSnapshotVersionGlitch &&
          value['available'] == true &&
          value['model'] is String &&
          value['model'] == health['translate_model']
      ? value['model'] as String
      : null;
}

bool assistantContextOutputGlitch(Map<String, dynamic> health) =>
    assistantSummaryModelGlitch(health) != null &&
    health['translate_context_outputs'] is List &&
    (health['translate_context_outputs'] as List).contains('snapshot_v1');

bool assistantContextOutputFitsGlitch(
  List<String> texts,
  Map<String, String>? snapshot,
  ({String source, String target})? previous,
) =>
    texts.isNotEmpty &&
    texts.length <= 64 &&
    [
          ...texts,
          if (previous != null) ...[previous.source, previous.target],
        ].fold<int>(0, (n, text) => n + utf8.encode(text).length) <=
        32768 &&
    utf8
            .encode(
              jsonEncode({
                'texts': texts,
                'context_snapshot': snapshot,
                if (previous != null)
                  'previous': {
                    'text': previous.source,
                    'translation': previous.target,
                  },
              }),
            )
            .length <=
        60000;

Future<Map<String, String>> assistantPageSummaryGlitch(
  String url,
  String token, {
  required String model,
  required String source,
  required String target,
  required List<Map<String, String>> pairs,
  Map<String, String>? previous,
  GlitchRequestCancellation? cancellation,
}) async {
  validatePageSummaryInputGlitch(pairs, previous);
  final body = <String, Object?>{
    'model': model,
    'source': source,
    'target': target,
    'previous_snapshot': previous,
    'pairs': pairs,
  };
  if (utf8.encode(jsonEncode(body)).length > 65536) {
    throw const HttpException('too_large');
  }
  final dynamic response = await assistantPostGlitch(
    url,
    token,
    'v1/translate/context-summary',
    body,
    timeout: const Duration(seconds: 125),
    maxBytes: 65536,
    cancellation: cancellation,
  );
  if (response is! Map || response['model'] != model) {
    throw const HttpException('model_changed');
  }
  return pageSnapshotGlitch(response['snapshot']);
}

String assistantProviderContextGlitch(
  String url,
  String token,
  Map<String, dynamic> health,
  String? series,
) => jsonEncode([
  url.trim(),
  sha256.convert(utf8.encode(token)).toString(),
  health['translate_model'],
  series,
  assistantExplicitContextGlitch(health),
]);
