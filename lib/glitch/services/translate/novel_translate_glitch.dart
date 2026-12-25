import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:mangayomi/glitch/repositories/novel_translation_store_glitch.dart';
import 'package:crypto/crypto.dart';

import 'dart:convert';
import 'dart:io';

import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/glitch/services/translate/page_context_glitch.dart';
import 'package:mangayomi/glitch/services/translate/assistant_context_glitch.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as parser;
import 'package:mangayomi/glitch/services/isolate_service_glitch.dart';
import 'package:mangayomi/glitch/services/translate/ai_api_glitch.dart';
import 'package:mangayomi/glitch/services/translate/page_translate_glitch.dart';
import 'package:mangayomi/glitch/services/translate/assistant_novel_job_glitch.dart';
import 'package:mangayomi/glitch/services/translate/assistant_translate_glitch.dart';
import 'package:mangayomi/glitch/services/translate/geniex_translate_glitch.dart';

Future<({String key, PageContextGlitch? context})> novelContextGlitch(
  Chapter? chapter,
  String provider,
  String source,
  String target,
  String url,
  String token,
  bool enabled, {
  bool network = true,
  Map<String, dynamic>? liveHealth,
}) async {
  if (provider == PageTranslateSettingGlitch.translatorPlatform ||
      provider == PageTranslateSettingGlitch.translatorGeniex) {
    return (
      key: jsonEncode(['novel', provider, source, target]),
      context: null,
    );
  }
  final cloud = provider != PageTranslateSettingGlitch.translatorAssistant;
  if (cloud) await aiApiSettingGlitch.load();
  final ai = aiApiSettingGlitch.current;
  if (!cloud && network && liveHealth == null) {
    await assistantContextHealthGlitch(url, token);
  }
  final health = cloud
      ? <String, dynamic>{}
      : liveHealth ?? await assistantCacheHealthGlitch(url, token);
  final scope = <Object?>[
    'novel',
    source,
    target,
    cloud
        ? aiApiTranslateContextGlitch(ai, provider, ai.novelInstructions)
        : '$url|${health['translate_model']}',
    sha256
        .convert(
          utf8.encode(cloud ? await AiApiKeysGlitch.read(provider) : token),
        )
        .toString(),
  ];
  final summary =
      enabled && (cloud || assistantSummaryModelGlitch(health) != null);
  final context = summary
      ? PageContextGlitch.forChapter(
          chapter,
          scope,
          pageCount: 1,
          revision: (value) =>
              novelTranslationStoreGlitch.version(value.mangaId!, value.id!),
        )
      : null;
  return (
    key: jsonEncode([
      ...scope,
      summary,
      await context?.before(0),
      await context?.evidenceBefore(0),
    ]),
    context: context,
  );
}

final _novelTranslationTails = <String, Future<void>>{};

Future<String> translateNovelHtmlGlitch(
  String html, {
  required String url,
  required String token,
  required String source,
  required String target,
  String? series,
  String? chapter,
  String? jobIdentity,
  bool consistencySummary = false,
  Chapter? contextChapter,
  void Function(String)? onContext,
  String translator = PageTranslateSettingGlitch.translatorAssistant,
  required GlitchRequestCancellation cancellation,
}) async {
  final platform = translator == PageTranslateSettingGlitch.translatorPlatform;
  final geniex = translator == PageTranslateSettingGlitch.translatorGeniex;
  consistencySummary = consistencySummary && !platform && !geniex;
  final serialKey =
      '${contextChapter?.mangaId ?? series}|$translator|$source|$target';
  final preceding = consistencySummary
      ? _novelTranslationTails[serialKey]
      : null;
  final completed = consistencySummary ? Completer<void>() : null;
  if (completed != null) _novelTranslationTails[serialKey] = completed.future;
  try {
    await preceding;
    cancellation.throwIfCancelled();
    if (source == target) return html;
    final document = parser.parse(html);
    final nodes = <dom.Text>[];
    void visit(dom.Node node) {
      if (node is dom.Element &&
          const {
            'script',
            'style',
            'head',
            'rt',
            'rp',
          }.contains(node.localName)) {
        return;
      }
      if (node is dom.Text && node.data.trim().isNotEmpty) nodes.add(node);
      for (final child in node.nodes) {
        visit(child);
      }
    }

    visit(document.body!);
    if (nodes.isEmpty && !consistencySummary) return html;
    final texts = <String>[];
    final counts = <int>[];
    const chunkSize = 1200;
    for (final node in nodes) {
      final runes = node.data.runes.toList();
      var count = 0;
      for (var start = 0; start < runes.length; start += chunkSize) {
        texts.add(String.fromCharCodes(runes.skip(start).take(chunkSize)));
        count++;
      }
      counts.add(count);
    }
    final cloud =
        !platform &&
        !geniex &&
        translator != PageTranslateSettingGlitch.translatorAssistant;
    if (cloud) await aiApiSettingGlitch.load();
    final health = cloud || platform || geniex
        ? <String, dynamic>{}
        : await assistantContextHealthGlitch(url, token);
    final summaryModel = assistantSummaryModelGlitch(health);
    consistencySummary = consistencySummary && (cloud || summaryModel != null);
    final translationContext = await novelContextGlitch(
      contextChapter,
      translator,
      source,
      target,
      url,
      token,
      consistencySummary,
      liveHealth: health,
    );
    onContext?.call(translationContext.key);
    final context = translationContext.context;
    await context?.prepare(0, texts, cancellation);
    final snapshot = await context?.before(0);
    Map<String, String>? generatedSnapshot;
    final combined =
        consistencySummary &&
        !cloud &&
        assistantContextOutputGlitch(health) &&
        assistantContextOutputFitsGlitch(texts, snapshot, null);
    if (texts.isEmpty && consistencySummary) {
      generatedSnapshot =
          snapshot ?? {for (final field in pageSnapshotFieldsGlitch) field: ''};
    }
    final translated = texts.isEmpty
        ? <String>[]
        : geniex
        ? await geniexTranslateTextsGlitch(
            texts,
            novel: true,
            source: source,
            target: target,
            cancellation: cancellation,
          )
        : platform
        ? await translateTextsGlitch(
            texts,
            source,
            target,
            cancellation: cancellation,
          )
        : cloud
        ? await aiApiTranslateGlitch(
            translator,
            texts,
            key: await AiApiKeysGlitch.read(translator),
            model: aiApiSettingGlitch.current.model(translator),
            base: aiApiSettingGlitch.current.endpoint(translator),
            source: source,
            target: target,
            instructions: aiApiSettingGlitch.current.novelInstructions,
            outputTokens: aiApiSettingGlitch.current.outputTokens,
            novel: true,
            snapshot: snapshot,
            onSnapshot: consistencySummary
                ? (value) => generatedSnapshot = value
                : null,
            cancellation: cancellation,
            timeout: const Duration(minutes: 11),
          )
        : jobIdentity != null && await assistantNovelJobsGlitch(url, token)
        ? await assistantNovelJobGlitch(
            url,
            token,
            texts,
            source: source,
            target: target,
            series: assistantExplicitContextGlitch(health) ? series : null,
            chapter: chapter,
            identity: jobIdentity,
            explicitContext: assistantExplicitContextGlitch(health),
            expectedModel: combined ? summaryModel : null,
            onSnapshot: combined ? (value) => generatedSnapshot = value : null,
            snapshot: snapshot,
            cancellation: cancellation,
          )
        : await assistantTranslateNovelGlitch(
            url,
            token,
            texts,
            source: source,
            target: target,
            series: assistantExplicitContextGlitch(health) ? series : null,
            chapter: chapter,
            explicitContext: assistantExplicitContextGlitch(health),
            expectedModel: combined ? summaryModel : null,
            onSnapshot: combined ? (value) => generatedSnapshot = value : null,
            snapshot: snapshot,
            cancellation: cancellation,
          );
    cancellation.throwIfCancelled();
    var index = 0;
    for (var i = 0; i < nodes.length; i++) {
      final original = nodes[i].data;
      final leading = RegExp(r'^\s*').stringMatch(original)!;
      final trailing = RegExp(r'\s*$').stringMatch(original)!;
      nodes[i].data =
          leading +
          translated.sublist(index, index + counts[i]).join().trim() +
          trailing;
      index += counts[i];
    }
    if (consistencySummary && !cloud && !combined && context != null) {
      try {
        var previous = snapshot;
        for (var start = 0; start < texts.length;) {
          final pairs = <Map<String, String>>[];
          var bytes = 0;
          while (start < texts.length && pairs.length < 64) {
            final pair = {
              'text': texts[start],
              'translation': translated[start],
            };
            final size = pair.values.fold<int>(
              0,
              (n, text) => n + utf8.encode(text).length,
            );
            if (size > 32768) throw const FormatException('too_large');
            if (bytes + size > 32768) break;
            start++;
            if (pair.values.any((text) => text.trim().isEmpty)) continue;
            pairs.add(pair);
            bytes += size;
          }
          if (pairs.isNotEmpty) {
            previous = await assistantPageSummaryGlitch(
              url,
              token,
              model: summaryModel!,
              source: source,
              target: target,
              previous: previous,
              pairs: pairs,
              cancellation: cancellation,
            );
          }
        }
        generatedSnapshot = previous;
      } catch (error) {
        debugPrint(
          '[GlitchTranslate] novel summary unavailable: ${error.runtimeType}',
        );
        cancellation.throwIfCancelled();
      }
    }
    if (context != null && generatedSnapshot != null) {
      try {
        await context.record(
          0,
          texts,
          translated,
          (_, _) async => generatedSnapshot!,
          cancellation,
          generatedSnapshot: generatedSnapshot,
        );
      } catch (error) {
        debugPrint(
          '[GlitchTranslate] novel summary unavailable: ${error.runtimeType}',
        );
        cancellation.throwIfCancelled();
      }
    }
    return document.outerHtml;
  } on HttpException catch (error) {
    if (error.message == 'model_changed') resetAssistantContextHealthGlitch();
    rethrow;
  } finally {
    completed?.complete();
    if (completed != null &&
        identical(_novelTranslationTails[serialKey], completed.future)) {
      _novelTranslationTails.remove(serialKey);
    }
  }
}
