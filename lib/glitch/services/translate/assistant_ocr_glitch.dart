import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:mangayomi/utils/extension_request.dart';
import 'package:flutter/foundation.dart';
import 'package:mangayomi/glitch/services/translate/page_translate_glitch.dart';
import 'package:mangayomi/glitch/services/translate/assistant_client_glitch.dart';

String assistantNameGlitch(String name) =>
    String.fromCharCodes(name.runes.take(120));

Future<({List<TextBlockGlitch> blocks, String? pageHash, bool cached})>
assistantRecognizePageGlitch(
  String url,
  String token,
  Uint8List image, {
  required String lang,
  String? target,
  String? series,
  String? chapter,
  int? page,
  Duration timeout = const Duration(minutes: 3),
  GlitchRequestCancellation? cancellation,
}) async {
  final dynamic body = await assistantPostGlitch(
    url,
    token,
    'v1/ocr/page',
    const {},
    bodyBytes: await compute(_pageBodyGlitch, (
      image,
      {
        'lang': lang,
        if (target != null && target.isNotEmpty) 'target': target,
        if (series != null && series.isNotEmpty)
          'series': assistantNameGlitch(series),
        if (chapter != null && chapter.isNotEmpty)
          'chapter': assistantNameGlitch(chapter),
        'page': ?page,
      },
    )),
    timeout: timeout,
    cancellation: cancellation,
  );
  return assistantPageResultGlitch(body);
}

Uint8List _pageBodyGlitch((Uint8List, Map<String, Object?>) request) =>
    utf8.encode(jsonEncode({'image': base64Encode(request.$1), ...request.$2}));

({List<TextBlockGlitch> blocks, String? pageHash, bool cached})
assistantPageResultGlitch(dynamic body) {
  final dynamic blocks = body is Map ? body['blocks'] : null;
  if (blocks is! List || blocks.length > 256) {
    throw const HttpException('bad_response');
  }
  final dynamic hash = body['page_hash'];
  return (
    blocks: [for (final block in blocks) _pageBlock(block)],
    pageHash: hash is String && hash.length <= 128 ? hash : null,
    cached: body['cached'] == true,
  );
}

TextBlockGlitch _pageBlock(dynamic block) {
  if (block is! Map ||
      block['text'] is! String ||
      (block['text'] as String).length > 16384 ||
      block['rect'] is! List ||
      (block.containsKey('plain') && block['plain'] is! bool) ||
      (block.containsKey('translation') &&
          (block['translation'] is! String ||
              (block['translation'] as String).length > 16384))) {
    throw const HttpException('bad_response');
  }
  final rect = block['rect'] as List;
  if (rect.length != 4 ||
      rect.any((v) => v is! num || !v.isFinite || v < 0 || v > 1)) {
    throw const HttpException('bad_response');
  }
  final r = ui.Rect.fromLTWH(
    (rect[0] as num).toDouble(),
    (rect[1] as num).toDouble(),
    (rect[2] as num).toDouble(),
    (rect[3] as num).toDouble(),
  );
  if (r.isEmpty || r.right > 1.000001 || r.bottom > 1.000001) {
    throw const HttpException('bad_response');
  }
  return TextBlockGlitch(
    r,
    block['text'] as String,
    r.height > r.width * 1.5,
    plain: block['plain'] != false,
    translation: block['translation'] as String?,
  );
}
