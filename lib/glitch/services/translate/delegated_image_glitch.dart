import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' show Rect;

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/glitch/repositories/page_translation_cache_glitch.dart';
import 'package:mangayomi/glitch/services/atomic_json_glitch.dart';
import 'package:mangayomi/glitch/services/isolate_service_glitch.dart';
import 'package:mangayomi/glitch/services/translate/assistant_client_glitch.dart';
import 'package:mangayomi/glitch/services/translate/assistant_context_glitch.dart';
import 'package:mangayomi/glitch/services/translate/assistant_ocr_glitch.dart';
import 'package:mangayomi/glitch/services/translate/page_context_glitch.dart';
import 'package:mangayomi/glitch/services/translate/page_translate_glitch.dart';
import 'package:mangayomi/glitch/services/upscale/remote_upscale_glitch.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

String _canonical(dynamic value) {
  dynamic sorted(dynamic value) => value is Map
      ? {
          for (final key in (value.keys.cast<String>().toList()..sort()))
            key: sorted(value[key]),
        }
      : value is List
      ? value.map(sorted).toList()
      : value;
  return jsonEncode(sorted(value));
}

String _hash(dynamic value) =>
    sha256.convert(utf8.encode(_canonical(value))).toString();
bool _same(dynamic a, dynamic b) => _canonical(a) == _canonical(b);
final _applied = <String, int>{};
final _draining = <String>{};
final _imports = <(String, int), Future<Map<String, dynamic>>>{};

@visibleForTesting
int get appliedImageJobCountGlitch => _applied.length;

void _trimApplied() {
  if (_applied.length <= 64) return;
  final active = {..._draining, for (final id in _imports.keys) id.$1};
  final oldest = _applied.keys
      .where((key) => !active.contains(key))
      .take(_applied.length - 64)
      .toList();
  for (final key in oldest) {
    _applied.remove(key);
  }
}

class DelegatedImageGlitch {
  DelegatedImageGlitch(
    this.chapter,
    this.setting,
    this.source,
    this.target,
    this.series,
    this.chapterName,
    this.config,
    this.health,
  );
  final Chapter chapter;
  final PageTranslateSettingGlitch setting;
  final String source, target, series, chapterName;
  final RemoteUpscaleConfigGlitch config;
  final Map<String, dynamic> health;
  String get owner => pageCacheOwnerGlitch(chapter)!;
  int get version => pageTranslationCacheGlitch.version(owner);
  String get providerContext =>
      assistantProviderContextGlitch(config.url, config.token, health, series);
  PageContextGlitch? context(int total) => setting.effectiveConsistencySummary
      ? PageContextGlitch.forChapter(chapter, [
          source,
          target,
          providerContext,
          setting.compatible,
        ], pageCount: total)
      : null;
  String get scope => _canonical([
    owner,
    source,
    target,
    providerContext,
    setting.compatible,
    setting.effectiveConsistencySummary,
  ]);
  Future<File> get file => descriptorFile(owner, config);
  static Future<File> descriptorFile(
    String owner,
    RemoteUpscaleConfigGlitch config,
  ) async => File(
    '${(await getApplicationSupportDirectory()).path}/glitch_translate/${_hash(['image-job-v1', owner, config.url.trim(), _hash(config.token)])}.json',
  );

  static Future<DelegatedImageGlitch?> capture(
    Chapter chapter,
    PageTranslateSettingGlitch setting,
    String source,
    String target,
    String series,
    String chapterName,
  ) async {
    if (pageCacheOwnerGlitch(chapter) == null) return null;
    final config = RemoteUpscaleConfigStoreGlitch.current;
    final health = await assistantContextHealthGlitch(config.url, config.token);
    final capability = health['download_image_translation'];
    if (capability is! Map || capability['version'] != 'image_translation_v1') {
      return null;
    }
    if (capability['available'] != true ||
        capability['model'] != health['translate_model'] ||
        capability['compatibility'] is! List ||
        !(capability['compatibility'] as List).contains(setting.compatible)) {
      throw const HttpException('image_translation_unsupported');
    }
    if (setting.effectiveConsistencySummary &&
        (capability['context_outputs'] is! List ||
            !(capability['context_outputs'] as List).contains('snapshot_v1'))) {
      throw const HttpException('context_summary_unsupported');
    }
    return DelegatedImageGlitch(
      chapter,
      setting,
      source,
      target,
      series,
      chapterName,
      config,
      health,
    );
  }

  File _part(File root, int page) {
    final id = md5.convert(
      utf8.encode('image-job-v1:${p.basename(root.path)}:$page'),
    );
    return File(p.join(root.parent.path, '$id.json'));
  }

  Future<Map<String, dynamic>?> _json(File f) async {
    if (!await f.exists()) return null;
    final value = jsonDecode(await f.readAsString());
    if (value is! Map<String, dynamic>) {
      throw const FormatException('invalid_image_job');
    }
    return value;
  }

  Future<Map<String, dynamic>?> _read(File f, int expected) =>
      pageTranslationCacheGlitch.read(f, owner, expected, () => _json(f));

  Future<Map<String, dynamic>?> read({bool includePages = true}) async {
    final expected = version;
    final f = await file;
    final state = await _read(f, expected);
    if (state == null) return null;
    if (state['descriptor'] is! Map ||
        state['descriptor']['urls'] is! List ||
        state['fingerprint'] != _hash(state['descriptor']) ||
        (state.containsKey('pages') && state['pages'] is! List)) {
      throw const FormatException('invalid_image_job');
    }
    final progress = await _read(_part(f, -1), expected);
    if (progress?['fingerprint'] != state['fingerprint'] ||
        state.containsKey('pages')) {
      await save(state, expected, repair: true);
    } else {
      _loadProgress(state, progress!);
    }
    if (includePages) {
      state['pages'] = [
        for (var i = 0; i < state['count']; i++)
          await _cached(f, state, i, expected),
      ];
    }
    return state;
  }

  void _loadProgress(
    Map<String, dynamic> state,
    Map<String, dynamic> progress,
  ) {
    final count = progress['count'];
    if (count is! int ||
        count < 0 ||
        count > (state['descriptor']['urls'] as List).length) {
      throw const FormatException('invalid_image_job');
    }
    state['count'] = count;
    if (progress['expired'] == true) state['expired'] = true;
  }

  bool _matchesPage(
    Map<String, dynamic> result,
    Map<String, dynamic> state,
    int page,
  ) =>
      result['version'] == 'image_translation_v1' &&
      result['job_key'] == state['key'] &&
      result['descriptor_fingerprint'] == state['fingerprint'] &&
      result['page'] == page &&
      result['total'] == (state['descriptor']['urls'] as List).length &&
      result['prefix_end'] == page + 1 &&
      result['cached'] == true &&
      RegExp(r'^[a-f0-9]{64}$').hasMatch('${result['page_hash']}');

  Future<Map<String, dynamic>> _cached(
    File f,
    Map<String, dynamic> state,
    int page,
    int expected,
  ) async {
    final result = await _read(_part(f, page), expected);
    if (result == null || !_matchesPage(result, state, page)) {
      throw const FormatException('invalid_image_job');
    }
    return result;
  }

  Future<void> save(
    Map<String, dynamic> state,
    int expected, {
    bool repair = false,
  }) async {
    final f = await file;
    final progress = _part(f, -1);
    final pages = state['pages'] as List? ?? const [];
    await pageTranslationCacheGlitch.write(f, owner, expected, () async {
      if (repair) {
        final current = await _json(f);
        if (current?['fingerprint'] != state['fingerprint']) {
          throw const GlitchRequestCancelled();
        }
        final latest = await _json(progress);
        if (latest?['fingerprint'] == state['fingerprint'] &&
            !current!.containsKey('pages')) {
          _loadProgress(state, latest!);
          return;
        }
      }
      for (var i = 0; i < pages.length; i++) {
        await writeJsonFileGlitch(_part(f, i), pages[i]);
      }
      state['count'] = pages.length;
      await writeJsonFileGlitch(progress, {
        'fingerprint': state['fingerprint'],
        'count': pages.length,
        if (state['expired'] == true) 'expired': true,
      });
      await writeJsonFileGlitch(f, {
        'descriptor': state['descriptor'],
        'fingerprint': state['fingerprint'],
        'key': state['key'],
      });
    }, related: [progress, for (var i = 0; i < pages.length; i++) _part(f, i)]);
    state.remove('pages');
  }

  Future<Map<String, dynamic>> _progress(
    File f,
    Map<String, dynamic> state,
    int expected,
  ) async {
    final progress = await _read(_part(f, -1), expected);
    if (progress == null || progress['fingerprint'] != state['fingerprint']) {
      throw const GlitchRequestCancelled();
    }
    return progress;
  }

  Future<void> _update(
    Map<String, dynamic> state,
    int expected, {
    Map<String, dynamic>? result,
  }) async {
    final f = await file;
    final progress = _part(f, -1);
    final page = result?['page'] as int?;
    await pageTranslationCacheGlitch.write(progress, owner, expected, () async {
      final current = await _json(progress);
      if (current == null || current['fingerprint'] != state['fingerprint']) {
        throw const GlitchRequestCancelled();
      }
      if (page == null) {
        current['expired'] = true;
      } else {
        if (current['count'] != page) throw const GlitchRequestCancelled();
        await writeJsonFileGlitch(_part(f, page), result);
        current['count'] = page + 1;
      }
      await writeJsonFileGlitch(progress, current);
    }, related: [if (page != null) _part(f, page)]);
  }

  Future<Map<String, dynamic>> prepare(
    String identity,
    int generation,
    List<String> urls,
  ) async {
    if (urls.isEmpty || urls.length > 2000) {
      throw const FormatException('too_large');
    }
    final expected = version;
    final saved = await read(includePages: false);
    if (saved != null) {
      final d = saved['descriptor'] as Map;
      if (d['scope'] == scope &&
          (d['ocr'] ?? 'assistant:nova') == setting.ocr &&
          d['post']['chapter'] == assistantNameGlitch(chapterName) &&
          d['identity'] == identity &&
          d['generation'] == generation &&
          _same(d['urls'], urls)) {
        return saved;
      }
    }
    final ctx = context(urls.length);
    final snapshot = await ctx?.before(0);
    final post = <String, dynamic>{
      'source': source,
      'target': target,
      'series': assistantNameGlitch(series),
      'chapter': assistantNameGlitch(chapterName),
      'contract': 'image_translation_v1',
      'model': health['translate_model'],
      'compatibility': setting.compatible,
      if (assistantExplicitContextGlitch(health))
        'context_policy': 'explicit_previous_v1',
      if (setting.effectiveConsistencySummary) 'context_output': 'snapshot_v1',
      'context_snapshot': ?snapshot,
    };
    final descriptor = {
      'scope': scope,
      'ocr': setting.ocr,
      'scope_generation': DateTime.now().microsecondsSinceEpoch,
      'identity': identity,
      'generation': generation,
      'urls': urls,
      'post': post,
      'seed_evidence': await ctx?.evidenceBefore(0),
      'context_scope': ctx?.scope,
    };
    final fingerprint = _hash(descriptor);
    final state = <String, dynamic>{
      'descriptor': descriptor,
      'fingerprint': fingerprint,
      'key': sha1.convert(utf8.encode('$identity|$fingerprint')).toString(),
      'pages': <dynamic>[],
    };
    if (utf8
            .encode(
              jsonEncode({...post, 'descriptor_fingerprint': fingerprint}),
            )
            .length >
        65536) {
      throw const FormatException('too_large');
    }
    await save(state, expected);
    return state;
  }

  Future<void> importAll(Map<String, dynamic> initial) async {
    final key = initial['key'] as String;
    if (!_draining.add(key)) return;
    final total = ((initial['descriptor'] as Map)['urls'] as List).length;
    try {
      for (var page = (_applied[key] ?? -1) + 1; page < total; page++) {
        await importPage(initial, page, GlitchRequestCancellation());
      }
      final saved = await read(includePages: false);
      if (saved == null ||
          saved['fingerprint'] != initial['fingerprint'] ||
          saved['count'] != total) {
        return;
      }
      await assistantRequestGlitch(
        'DELETE',
        remoteUpscaleEndpointGlitch(
          config.url,
          'v1/download/job/${initial['key']}',
        ),
        config.token,
      );
    } catch (error) {
      debugPrint(
        '[GlitchTranslate] delegated import unavailable: ${error.runtimeType}',
      );
    } finally {
      _draining.remove(key);
      _trimApplied();
    }
  }

  Future<Map<String, dynamic>> importPage(
    Map<String, dynamic> initial,
    int page,
    GlitchRequestCancellation cancellation,
  ) async {
    cancellation.throwIfCancelled();
    final id = (initial['key'] as String, page);
    var task = _imports[id];
    if (task == null) {
      final work = _importPage(initial, page, GlitchRequestCancellation());
      task = work.whenComplete(() {
        _imports.remove(id);
        _trimApplied();
      });
      _imports[id] = task;
    }
    final cancelled = Completer<Map<String, dynamic>>();
    final detach = cancellation.listen(
      () => cancelled.completeError(const GlitchRequestCancelled()),
    );
    try {
      final result = await Future.any([task, cancelled.future]);
      cancellation.throwIfCancelled();
      return result;
    } finally {
      detach();
    }
  }

  Future<Map<String, dynamic>> _importPage(
    Map<String, dynamic> initial,
    int page,
    GlitchRequestCancellation cancellation,
  ) async {
    final expected = version;
    final d = initial['descriptor'] as Map;
    final post = d['post'] as Map;
    final total = (d['urls'] as List).length;
    if (d['scope'] != scope) {
      throw const GlitchRequestCancelled();
    }
    final ctx = context(total);
    if (ctx?.scope != d['context_scope'] ||
        !_same(await ctx?.before(0), post['context_snapshot']) ||
        await ctx?.evidenceBefore(0) != d['seed_evidence']) {
      throw const GlitchRequestCancelled();
    }
    if (page < 0 || page >= total) throw const FormatException('bad_page');
    if (page > 0 &&
        (ctx != null || page > initial['count']) &&
        (_applied[initial['key']] ?? -1) < page - 1) {
      await importPage(initial, page - 1, cancellation);
    }
    final f = await file;
    final progress = await _progress(f, initial, expected);
    final count = progress['count'] as int;
    Map<String, dynamic> result;
    if (page < count) {
      result = await _cached(f, initial, page, expected);
    } else {
      if (page != count) throw const FormatException('context_blocked');
      if (progress['expired'] == true) throw const HttpException('not_found');
      final pending = await _read(_part(f, page), expected);
      if (pending != null && _matchesPage(pending, initial, page)) {
        result = pending;
      } else {
        final cap = health['download_image_translation'] as Map?;
        final wait = (cap?['wait_timeout_ms'] as num?)?.toInt() ?? 300000;
        final dynamic response = await assistantPostGlitch(
          config.url,
          config.token,
          'v1/download/job/${initial['key']}/translation/$page',
          const {},
          method: 'GET',
          timeout: Duration(milliseconds: wait.clamp(1000, 300000) + 5000),
          maxBytes: 1024 * 1024,
          cancellation: cancellation,
        );
        if (response is! Map<String, dynamic>) {
          throw const FormatException('bad_response');
        }
        result = response;
        validate(result, initial, page, [
          if (page > 0) await _cached(f, initial, page - 1, expected),
        ]);
      }
      cancellation.throwIfCancelled();
      await _update(initial, expected, result: result);
    }
    cancellation.throwIfCancelled();
    if (ctx != null) {
      final blocks = (result['blocks'] as List).cast<Map>();
      await ctx.record(
        page,
        blocks.map((b) => b['text'] as String).toList(),
        blocks.map((b) => b['translation'] as String).toList(),
        (_, _) => throw StateError('Delegated replay must not generate'),
        cancellation,
        generatedSnapshot: result['context_snapshot'] == null
            ? null
            : pageSnapshotGlitch(result['context_snapshot']),
      );
    }
    final key = initial['key'] as String;
    final previous = _applied.remove(key) ?? -1;
    _applied[key] = previous > page ? previous : page;
    return result;
  }

  void validate(
    Map<String, dynamic> r,
    Map<String, dynamic> state,
    int page,
    List<dynamic> prior,
  ) {
    final d = state['descriptor'] as Map;
    final post = d['post'] as Map;
    if (!_matchesPage(r, state, page) ||
        r['expires_at'] is! int ||
        (r['expires_at'] as int) <=
            DateTime.now().millisecondsSinceEpoch ~/ 1000) {
      throw const FormatException('bad_response');
    }
    for (final key in [
      'source',
      'target',
      'series',
      'chapter',
      'model',
      'compatibility',
      'context_policy',
      'context_output',
    ]) {
      if (!_same(r[key], post[key])) {
        throw const FormatException('job_conflict');
      }
    }
    dynamic previous = post['previous'];
    dynamic snapshot = post['context_snapshot'];
    for (final entry in prior) {
      if (page > 1 && prior.length == 1) previous = entry['previous'];
      for (final block in entry['blocks'] as List) {
        if ((block['text'] as String).trim().isNotEmpty) {
          previous = {
            'text': block['text'],
            'translation': block['translation'],
          };
        }
      }
      snapshot = entry['context_snapshot'] ?? snapshot;
    }
    if (!_same(r['previous'], previous) ||
        !_same(r['input_context_snapshot'], snapshot)) {
      throw const FormatException('context_blocked');
    }
    final blocks = r['blocks'];
    if (blocks is! List || blocks.length > 64) {
      throw const FormatException('too_large');
    }
    var inputBytes = previous == null
        ? 0
        : utf8.encode(previous['text'] as String).length +
              utf8.encode(previous['translation'] as String).length;
    var outputBytes = 0;
    for (final block in blocks) {
      if (block is! Map ||
          block['text'] is! String ||
          block['translation'] is! String ||
          block['plain'] is! bool) {
        throw const FormatException('bad_response');
      }
      final text = block['text'] as String,
          translation = block['translation'] as String;
      final rect = block['rect'];
      if (rect is! List ||
          rect.length != 4 ||
          rect.any((v) => v is! num || !v.isFinite || v < 0 || v > 1) ||
          rect[2] <= 0 ||
          rect[3] <= 0 ||
          rect[0] + rect[2] > 1 + 1e-9 ||
          rect[1] + rect[3] > 1 + 1e-9 ||
          (text.trim().isEmpty
              ? translation != text
              : translation.trim().isEmpty)) {
        throw const FormatException('bad_response');
      }
      inputBytes += utf8.encode(text).length;
      outputBytes += utf8.encode(translation).length;
    }
    if (inputBytes > 32768 || outputBytes > 32768) {
      throw const FormatException('too_large');
    }
    if (setting.effectiveConsistencySummary) {
      if (blocks.any((b) => (b['text'] as String).trim().isNotEmpty)) {
        pageSnapshotGlitch(r['context_snapshot']);
      } else if (!_same(r['context_snapshot'], snapshot)) {
        throw const FormatException('invalid_summary');
      }
    } else if (r['context_snapshot'] != null ||
        r['input_context_snapshot'] != null) {
      throw const FormatException('invalid_summary');
    }
  }
}

Future<List<TranslatedBlockGlitch>?> delegatedPageGlitch(
  Chapter? chapter,
  PageTranslateSettingGlitch setting,
  String source,
  String target,
  String? series,
  String? chapterName,
  int? page,
  RemoteUpscaleConfigGlitch config,
  Map<String, dynamic> health,
  GlitchRequestCancellation cancellation, {
  bool cacheOnly = false,
  int? pageCount,
  String? digest,
}) async {
  if (chapter == null ||
      page == null ||
      !PageTranslateSettingGlitch.isAssistant(setting.ocr) ||
      pageCacheOwnerGlitch(chapter) == null) {
    return null;
  }
  final job = DelegatedImageGlitch(
    chapter,
    setting,
    source,
    target,
    series ?? '',
    chapterName ?? '',
    config,
    health,
  );
  final expected = job.version;
  final state = await job.read(includePages: false);
  if (state == null) return null;
  final descriptor = state['descriptor'] as Map;
  final total = (descriptor['urls'] as List).length;
  if (descriptor['scope'] != job.scope ||
      page < 0 ||
      page >= total ||
      (pageCount != null && pageCount != total) ||
      setting.ocr != (descriptor['ocr'] ?? 'assistant:nova') ||
      descriptor['post']['chapter'] != assistantNameGlitch(job.chapterName) ||
      ((cacheOnly || state['expired'] == true) && page >= state['count'])) {
    return null;
  }
  final ctx = job.context(total);
  if (ctx?.scope != descriptor['context_scope'] ||
      !_same(
        await ctx?.before(0),
        (descriptor['post'] as Map)['context_snapshot'],
      ) ||
      await ctx?.evidenceBefore(0) != descriptor['seed_evidence']) {
    return null;
  }
  try {
    cancellation.throwIfCancelled();
    final cached = page < state['count']
        ? await job._cached(await job.file, state, page, expected)
        : null;
    if (cached != null) {
      if (digest != null && cached['page_hash'] != digest) return null;
      if (ctx == null) await job._progress(await job.file, state, expected);
    }
    final result = cached != null && ctx == null
        ? cached
        : await job.importPage(state, page, cancellation);
    cancellation.throwIfCancelled();
    if (digest != null && result['page_hash'] != digest) return null;
    if (!cacheOnly && state['expired'] != true && state['count'] < total) {
      unawaited(job.importAll(state));
    }
    return [
      for (final block in (result['blocks'] as List).cast<Map>())
        if ((block['text'] as String).trim().isNotEmpty)
          TranslatedBlockGlitch(
            Rect.fromLTWH(
              (block['rect'][0] as num).toDouble(),
              (block['rect'][1] as num).toDouble(),
              (block['rect'][2] as num).toDouble(),
              (block['rect'][3] as num).toDouble(),
            ),
            block['text'] as String,
            block['translation'] as String,
            plain: block['plain'] as bool,
          ),
    ];
  } on HttpException catch (error) {
    if (error.message != 'not_found') rethrow;
    await job._update(state, expected);
    return null;
  }
}
