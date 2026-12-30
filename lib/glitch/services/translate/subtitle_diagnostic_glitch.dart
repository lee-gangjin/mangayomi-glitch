import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:mangayomi/utils/error_toast.dart';

void recordSubtitleFailureGlitch(String stage, Object error) {
  final message = switch (error) {
    FormatException(:final message) => message,
    HttpException(:final message) => message,
    _ => '',
  };
  final status = RegExp(
    r'^(?:ai_api_http_|Subtitle request failed: HTTP )(\d{3})$',
  ).firstMatch(message)?.group(1);
  final httpStatus =
      error is FormatException &&
          error.message == 'subtitle_load' &&
          error.source is int
      ? error.source as int
      : int.tryParse(status ?? '');
  final code =
      const {
        'subtitle_track_unselected',
        'subtitle_text_unavailable',
        'subtitle_load',
        'subtitle_too_large',
        'subtitle_format',
        'subtitle_time',
        'subtitle_segments',
        'ai_api_key_missing',
        'ai_api_model_missing',
        'ai_api_url_missing',
        'ai_api_bad_reply',
        'ai_api_incomplete',
        'ai_api_retry_after',
        'ai_api_rate_limited',
      }.contains(message)
      ? message
      : switch (message) {
          'Subtitle request failed: not UTF-8' => 'subtitle_encoding',
          'Subtitle request failed: too large' => 'subtitle_too_large',
          'Subtitle request failed: connection' => 'connection',
          _ => switch (error) {
            _ when httpStatus != null => 'http',
            TimeoutException() => 'timeout',
            SocketException() => 'connection',
            HandshakeException() => 'tls',
            FileSystemException() => 'file',
            PlatformException() => 'platform',
            FormatException() => 'format',
            _ => 'unknown',
          },
        };
  recordError(
    jsonEncode({
      'stage':
          const {
            'track',
            'read',
            'parse',
            'settings',
            'credentials',
            'cache',
            'clock',
            'translate',
            'display',
            'restore',
          }.contains(stage)
          ? stage
          : 'unknown',
      'code': code,
      if (httpStatus != null && httpStatus >= 100 && httpStatus <= 599)
        'http_status': httpStatus,
    }),
    source: 'subtitle_translation',
  );
}
