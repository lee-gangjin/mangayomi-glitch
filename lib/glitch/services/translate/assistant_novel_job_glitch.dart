import 'package:mangayomi/glitch/services/translate/assistant_context_glitch.dart';
import 'package:mangayomi/glitch/services/translate/page_context_glitch.dart';

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:mangayomi/utils/extension_request.dart';
import 'package:mangayomi/glitch/services/translate/assistant_client_glitch.dart';
import 'package:mangayomi/glitch/services/translate/assistant_ocr_glitch.dart';
import 'package:mangayomi/glitch/services/translate/assistant_translate_glitch.dart';
import 'package:mangayomi/glitch/services/upscale/remote_upscale_glitch.dart';

Future<bool> assistantNovelJobsGlitch(String url, String token) async {
  try {
    final body = await assistantContextHealthGlitch(url, token);
    final jobs = body['download_jobs'];
    return jobs is Map &&
        jobs['kinds'] is List &&
        (jobs['kinds'] as List).contains('novel');
  } catch (_) {
    return false;
  }
}

String assistantNovelJobKeyGlitch(
  String identity,
  String source,
  String target,
  List<String> texts,
) => sha1
    .convert(
      utf8.encode(
        '$identity|novel|$source|$target|'
        '${sha1.convert(utf8.encode(jsonEncode(texts)))}',
      ),
    )
    .toString();

Future<List<String>> assistantNovelJobGlitch(
  String url,
  String token,
  List<String> texts, {
  required String source,
  required String target,
  required String identity,
  String? series,
  String? chapter,
  bool explicitContext = false,
  Map<String, String>? snapshot,
  String? expectedModel,
  void Function(Map<String, String>?)? onSnapshot,
  GlitchRequestCancellation? cancellation,
  Duration interval = const Duration(seconds: 3),
}) async {
  if (assistantNovelTooLargeGlitch(texts)) {
    throw const HttpException('too_large');
  }
  final job = remoteUpscaleEndpointGlitch(
    url,
    'v1/download/job/${assistantNovelJobKeyGlitch(explicitContext ? jsonEncode([identity, "explicit_previous_v1", expectedModel, snapshot, onSnapshot != null]) : identity, source, target, texts)}',
  );
  Future<Map<String, dynamic>> register() async {
    cancellation?.throwIfCancelled();
    final requestBody = <String, Object?>{
      'kind': 'novel',
      if (onSnapshot != null) 'context_output': 'snapshot_v1',
      if (explicitContext) 'context_policy': 'explicit_previous_v1',
      if (explicitContext && snapshot != null) 'context_snapshot': snapshot,
      'model': ?expectedModel,
      'texts': texts,
      'source': source,
      'target': target,
      if (series != null && series.isNotEmpty)
        'series': assistantNameGlitch(series),
      if (chapter != null && chapter.isNotEmpty)
        'chapter': assistantNameGlitch(chapter),
      'title': ?chapter,
    };
    if (onSnapshot != null &&
        (expectedModel == null ||
            !explicitContext ||
            utf8.encode(jsonEncode(requestBody)).length > 65536)) {
      throw const HttpException('too_large');
    }
    final (code, body) = await _json('PUT', job, token, requestBody);
    if (code < 200 || code >= 300 || body == null) {
      throw HttpException(_error(code, body));
    }
    return body;
  }

  var status = await register();
  while (status['state'] != 'complete') {
    if (status['state'] == 'failed') {
      unawaited(_json('DELETE', job, token).catchError((_) => (0, null)));
      throw HttpException('${status['error'] ?? 'failed'}');
    }
    await _wait(interval, cancellation);
    final (code, body) = await _json('GET', job, token);
    if (code == 404) {
      status = await register();
    } else if (code != 200 || body == null) {
      throw HttpException(_error(code, body));
    } else {
      status = body;
    }
  }
  cancellation?.throwIfCancelled();
  final (code, bytes) = await assistantRequestGlitch(
    'GET',
    job.replace(path: '${job.path}/result'),
    token,
    maxBytes: onSnapshot != null ? 65536 : 16 << 20,
  );
  final dynamic decoded = bytes.isEmpty ? null : jsonDecode(utf8.decode(bytes));
  if (code != 200) {
    throw HttpException(
      _error(code, decoded is Map<String, dynamic> ? decoded : null),
    );
  }
  if (expectedModel != null &&
      (decoded is! Map || decoded['model'] != expectedModel)) {
    throw const HttpException('model_changed');
  }
  final dynamic out = decoded is Map ? decoded['texts'] : null;
  if (out is! List ||
      out.length != texts.length ||
      out.any((t) => t is! String || t.length > 16384)) {
    throw const HttpException('bad_response');
  }
  unawaited(_json('DELETE', job, token).catchError((_) => (0, null)));
  cancellation?.throwIfCancelled();
  if (onSnapshot != null) {
    for (var i = 0; i < texts.length; i++) {
      if (texts[i].trim().isEmpty
          ? out[i] != texts[i]
          : (out[i] as String).trim().isEmpty) {
        throw const HttpException('bad_response');
      }
    }
    if (out.fold<int>(0, (n, text) => n + utf8.encode(text as String).length) >
        32768) {
      throw const HttpException('too_large');
    }
    Map<String, String>? generated;
    try {
      generated = pageSnapshotGlitch(decoded['context_snapshot']);
    } catch (_) {}
    onSnapshot(generated);
  }
  return out.cast<String>();
}

String _error(int code, Map<String, dynamic>? body) {
  final error = body?['error'];
  return switch (error) {
    {'code': final String code} => code,
    final String code => code,
    _ => 'HTTP $code',
  };
}

Future<void> _wait(Duration duration, GlitchRequestCancellation? cancellation) {
  final done = Completer<void>();
  final timer = Timer(duration, done.complete);
  final detach = cancellation?.listen(() {
    if (!done.isCompleted) done.completeError(const GlitchRequestCancelled());
  });
  return done.future.whenComplete(() {
    timer.cancel();
    detach?.call();
  });
}

Future<(int, Map<String, dynamic>?)> _json(
  String method,
  Uri url,
  String token, [
  Map<String, Object?>? body,
]) async {
  final (code, bytes) = await assistantRequestGlitch(
    method,
    url,
    token,
    body: body,
  );
  final decoded = bytes.isEmpty ? null : jsonDecode(utf8.decode(bytes));
  return (code, decoded is Map<String, dynamic> ? decoded : null);
}
