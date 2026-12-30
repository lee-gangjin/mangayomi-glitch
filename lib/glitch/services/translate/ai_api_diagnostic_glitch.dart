import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:mangayomi/utils/error_toast.dart';

void Function(String) aiApiLogGlitch = (message) =>
    recordError(message, source: 'ai_api');

class AiApiDiagnosticGlitch {
  AiApiDiagnosticGlitch(String? model)
    : modelHash = model == null
          ? null
          : sha256.convert(utf8.encode(model)).toString();

  final String? modelHash;
  final String requestId = _requestId();
  String? responseId, contentType, finishReason;
  int? status;
  int? contentChars, jsonChars, jsonOffset;
  bool? hasCodeFence;
  String? _jsonError;
  int bytes = 0;
  bool omitPayload = false;
  bool subtitle = false;
  bool _logged = false;
  String credential = '';
  String? requestBody, content, json;
  final responseBytes = BytesBuilder(copy: false);
  bool responseComplete = false;

  Map<String, Object> _body(String name, String text) {
    var safe = text;
    String mask(Match match) => '*' * match.group(0)!.length;
    if (credential.isNotEmpty) {
      var value = credential;
      for (var i = 0; i < 3; i++) {
        safe = safe.replaceAll(value, '*' * value.length);
        final encoded = jsonEncode(value);
        value = encoded.substring(1, encoded.length - 1);
      }
    }
    for (final pattern in [
      r'''https?:(?:\\?/){2}[^\s"'<>]+''',
      r'''(?:authorization|cookie|token|api[_-]?key|password|secret)(?:\\*["'])?\s*[:=]\s*\\*["'][^"'\r\n]*["']''',
      r'''(?:authorization|cookie|token|api[_-]?key|password|secret)(?:\\*["'])?\s*[:=]\s*(?:\\*["'])?(?:Bearer\s+|Basic\s+)?[^\s,;"'\\}\)]+''',
      r'''(?:Bearer|Basic)\s+[^\s,;"'\\}\)]+''',
      r'/(?:Users|home)/[^/\s]+',
      r'C:\\Users\\[^\\\s]+',
    ]) {
      safe = safe.replaceAllMapped(RegExp(pattern, caseSensitive: false), mask);
    }
    var end = min(safe.length, 4096);
    if (end < safe.length &&
        end > 0 &&
        safe.codeUnitAt(end - 1) >= 0xd800 &&
        safe.codeUnitAt(end - 1) <= 0xdbff) {
      end--;
    }
    return {
      name: safe.substring(0, end),
      '${name}_chars': text.length,
      '${name}_truncated': end < text.length,
      '${name}_redacted': safe != text,
    };
  }

  static String _requestId() {
    final random = Random.secure();
    final bytes = List.generate(16, (_) => random.nextInt(256));
    bytes[6] = (bytes[6] & 15) | 64;
    bytes[8] = (bytes[8] & 63) | 128;
    final hex = bytes.map((v) => v.toRadixString(16).padLeft(2, '0')).join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
  }

  void response(HttpClientResponse response) {
    status = response.statusCode;
    final ids = response.headers['x-request-id'];
    if (ids?.length == 1 &&
        RegExp(
          r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
        ).hasMatch(ids!.single)) {
      responseId = ids.single;
    }
    final types = response.headers[HttpHeaders.contentTypeHeader];
    final type = types?.length == 1
        ? types!.single.split(';').first.trim().toLowerCase()
        : null;
    contentType =
        const [
          'application/json',
          'text/event-stream',
          'text/html',
          'text/plain',
        ].contains(type)
        ? type
        : 'other';
  }

  void finish(Object? value) {
    finishReason =
        const [
          'stop',
          'length',
          'content_filter',
          'tool_calls',
          'function_call',
          'completed',
          'incomplete',
          'end_turn',
          'max_tokens',
          'refusal',
        ].contains(value)
        ? value as String
        : 'other';
  }

  void fail(String stage, String kind) {
    if (_logged) return;
    _logged = true;
    try {
      if (omitPayload || subtitle) {
        aiApiLogGlitch(
          '[ai_api] ${jsonEncode({if (!subtitle) 'request_id': requestId, 'stage': stage, 'kind': kind, if (status != null) 'http_status': status, if (!subtitle && finishReason != null) 'finish_reason': finishReason})}',
        );
        return;
      }
      String responseText;
      var replacedUtf8 = false;
      try {
        responseText = utf8.decode(responseBytes.toBytes());
      } on FormatException {
        responseText = utf8.decode(
          responseBytes.toBytes(),
          allowMalformed: true,
        );
        replacedUtf8 = true;
      }
      aiApiLogGlitch(
        '[ai_api] ${jsonEncode({'request_id': requestId, if (responseId != null) 'response_id': responseId, if (modelHash != null) 'model_sha256': modelHash, 'stage': stage, 'kind': kind, if (status != null) 'http_status': status, if (contentType != null) 'content_type': contentType, 'bytes': bytes, if (finishReason != null) 'finish_reason': finishReason, if (contentChars != null) 'content_chars': contentChars, if (hasCodeFence != null) 'has_code_fence': hasCodeFence, if (jsonChars != null) 'json_chars': jsonChars, if (jsonOffset != null) 'json_offset': jsonOffset, if (_jsonError != null) 'json_error': _jsonError, if (requestBody != null) ..._body('request_body', requestBody!), ..._body('response_body', responseText), 'response_body_utf8_replaced': replacedUtf8, 'response_body_complete': responseComplete, 'response_body_captured_bytes': responseBytes.length, if (content != null) ..._body('content', content!), if (json != null) ..._body('json', json!)})}',
      );
    } catch (_) {}
  }

  Never invalidJson(FormatException error) {
    final offset = error.offset;
    if (offset != null && offset >= 0 && offset <= (jsonChars ?? 0)) {
      jsonOffset = offset;
    }
    _jsonError = switch (error.message) {
      'Unexpected character' => 'unexpected_character',
      'Unexpected end of input' => 'unexpected_end',
      'Control character in string' => 'control_character',
      'Invalid hex digit' ||
      'Invalid unicode escape' ||
      'Unrecognized string escape' => 'invalid_escape',
      'Unterminated number literal' ||
      'Missing expected digit' => 'invalid_number',
      _ => 'other',
    };
    bad('segments', 'invalid_json');
  }

  Never bad(String stage, String kind) {
    fail(stage, kind);
    throw const HttpException('ai_api_bad_reply');
  }
}
