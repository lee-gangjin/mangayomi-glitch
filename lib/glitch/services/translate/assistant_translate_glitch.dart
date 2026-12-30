import 'package:mangayomi/glitch/services/translate/page_context_glitch.dart';

import 'dart:convert';
import 'dart:io';

import 'package:mangayomi/utils/extension_request.dart';
import 'package:mangayomi/glitch/services/translate/assistant_client_glitch.dart';
import 'package:mangayomi/glitch/services/translate/assistant_ocr_glitch.dart';
import 'package:mangayomi/glitch/services/translate/page_translate_glitch.dart';

Future<List<String>> assistantTranslateMangaGlitch(
  String url,
  String token,
  List<String> texts, {
  required String source,
  required String target,
  String? series,
  String? chapter,
  int? page,
  String? pageHash,
  List<TextBlockGlitch>? blocks,
  bool compatible = false,
  bool explicitContext = false,
  Map<String, String>? snapshot,
  ({String source, String target})? previous,
  String? expectedModel,
  void Function(Map<String, String>?)? onSnapshot,
  Duration timeout = const Duration(minutes: 3),
  GlitchRequestCancellation? cancellation,
}) => _assistantTranslateGlitch(
  url,
  token,
  texts,
  source: source,
  target: target,
  series: series,
  chapter: chapter,
  page: page,
  pageHash: pageHash,
  blocks: blocks,
  compatible: compatible,
  explicitContext: explicitContext,
  snapshot: snapshot,
  previous: previous,
  expectedModel: expectedModel,
  onSnapshot: onSnapshot,
  timeout: timeout,
  cancellation: cancellation,
);

Future<List<String>> assistantTranslateNovelGlitch(
  String url,
  String token,
  List<String> texts, {
  required String source,
  required String target,
  String? series,
  String? chapter,
  bool explicitContext = false,
  Map<String, String>? snapshot,
  String? expectedModel,
  void Function(Map<String, String>?)? onSnapshot,
  GlitchRequestCancellation? cancellation,
}) => _assistantTranslateGlitch(
  url,
  token,
  texts,
  source: source,
  target: target,
  series: series,
  chapter: chapter,
  novel: true,
  explicitContext: explicitContext,
  snapshot: snapshot,
  expectedModel: expectedModel,
  onSnapshot: onSnapshot,
  timeout: const Duration(minutes: 11),
  cancellation: cancellation,
);

bool assistantNovelTooLargeGlitch(List<String> texts) =>
    texts.length > 16384 ||
    texts.fold<int>(0, (n, text) => n + utf8.encode(text).length) > 1024 * 1024;

Future<List<String>> _assistantTranslateGlitch(
  String url,
  String token,
  List<String> texts, {
  required String source,
  required String target,
  String? series,
  String? chapter,
  int? page,
  String? pageHash,
  List<TextBlockGlitch>? blocks,
  bool novel = false,
  bool compatible = false,
  bool explicitContext = false,
  Map<String, String>? snapshot,
  ({String source, String target})? previous,
  String? expectedModel,
  void Function(Map<String, String>?)? onSnapshot,
  required Duration timeout,
  GlitchRequestCancellation? cancellation,
}) async {
  final translated = <String>[];
  if (novel && assistantNovelTooLargeGlitch(texts)) {
    throw const HttpException('too_large');
  }
  var start = 0;
  while (start < texts.length) {
    var end = start;
    var bytes = 0;
    while (end < texts.length &&
        end - start <
            (compatible
                ? 1
                : novel
                ? texts.length
                : 64)) {
      final length = utf8.encode(texts[end]).length;
      if (length > 256 * 1024) throw const HttpException('too_large');
      if (!novel && bytes + length > 256 * 1024) break;
      bytes += length;
      end++;
    }
    final batch = texts.sublist(start, end);
    final requestBody = {
      'texts': batch,
      if (onSnapshot != null) 'context_output': 'snapshot_v1',
      if (onSnapshot != null) 'model': expectedModel,
      'source': source,
      'target': target,
      if (explicitContext) 'context_policy': 'explicit_previous_v1',
      if (explicitContext && snapshot != null) 'context_snapshot': snapshot,
      if (explicitContext && previous != null)
        'previous': {'text': previous.source, 'translation': previous.target},
      if (series != null && series.isNotEmpty)
        'series': assistantNameGlitch(series),
      if (chapter != null && chapter.isNotEmpty)
        'chapter': assistantNameGlitch(chapter),
      'page': ?page,
      if (pageHash != null &&
          pageHash.isNotEmpty &&
          start == 0 &&
          end == texts.length)
        'page_hash': pageHash,
      if (blocks != null &&
          blocks.length == texts.length &&
          start == 0 &&
          end == texts.length)
        'blocks': [
          for (final b in blocks)
            {
              'rect': [
                for (final v in [
                  b.rect.left,
                  b.rect.top,
                  b.rect.width,
                  b.rect.height,
                ])
                  (v * 1e6).round() / 1e6,
              ],
              'plain': b.plain,
            },
        ],
    };
    if (onSnapshot != null &&
        (expectedModel == null ||
            !explicitContext ||
            utf8.encode(jsonEncode(requestBody)).length > 65536)) {
      throw const HttpException('too_large');
    }
    final dynamic body = await assistantPostGlitch(
      url,
      token,
      novel ? 'v1/translate/novel/chapter' : 'v1/translate/manga',
      requestBody,
      timeout: onSnapshot == null ? timeout : const Duration(seconds: 125),
      cancellation: cancellation,
      maxBytes: onSnapshot == null ? (novel ? 16 : 4) * 1024 * 1024 : 65536,
    );
    if (expectedModel != null &&
        body is Map &&
        body['model'] != expectedModel) {
      throw const HttpException('model_changed');
    }
    final dynamic out = body is Map ? body['texts'] : null;
    if (out is! List ||
        out.length != batch.length ||
        out.any((t) => t is! String || t.length > 16384)) {
      throw const HttpException('bad_response');
    }
    if (onSnapshot != null) {
      for (var i = 0; i < batch.length; i++) {
        if (batch[i].trim().isEmpty
            ? out[i] != batch[i]
            : (out[i] as String).trim().isEmpty) {
          throw const HttpException('bad_response');
        }
      }
      if (out.fold<int>(
            0,
            (n, text) => n + utf8.encode(text as String).length,
          ) >
          32768) {
        throw const HttpException('too_large');
      }
      Map<String, String>? generated;
      try {
        generated = pageSnapshotGlitch(body['context_snapshot']);
      } catch (_) {}
      cancellation?.throwIfCancelled();
      onSnapshot(generated);
    }
    translated.addAll(out.cast<String>());
    start = end;
  }
  return translated;
}
