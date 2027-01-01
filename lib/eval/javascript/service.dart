import 'package:mangayomi/eval/javascript/runtime_glitch.dart'; // GLITCH
import 'dart:collection';
import 'dart:convert';

import 'package:flutter_qjs/flutter_qjs.dart';
import 'package:mangayomi/eval/javascript/dom_selector.dart';
import 'package:mangayomi/eval/javascript/js_errors.dart';
import 'package:mangayomi/eval/http_response_extensions.dart';
import 'package:mangayomi/eval/javascript/extractors.dart';
import 'package:mangayomi/eval/javascript/http.dart';
import 'package:mangayomi/eval/javascript/preferences.dart';
import 'package:mangayomi/eval/javascript/utils.dart';
import 'package:mangayomi/eval/model/filter.dart';
import 'package:mangayomi/eval/model/m_manga.dart';
import 'package:mangayomi/eval/model/m_pages.dart';
import 'package:mangayomi/eval/model/source_preference.dart';
import 'package:mangayomi/models/page.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/models/video.dart';

import '../interface.dart';

class JsExtensionService implements ExtensionService {
  bool get supportsReadProgressGlitch {
    _init();
    return runtime
            .evaluate('typeof extention.setReadProgress === "function"')
            .stringResult ==
        'true';
  }

  Future<bool> setReadProgressGlitch(
    String url,
    Map<String, dynamic> progress,
  ) async {
    if (!supportsReadProgressGlitch) return false;
    final result = await runtime.evaluateAsync(
      '(async () => { try { await extention.setReadProgress(${jsonEncode(url)}, ${jsonEncode(progress)}); return true; } catch (_) { return false; } })()',
    );
    _throwIfError(result, 'setReadProgress');
    return result.stringResult == 'true';
  }

  String sourceBaseUrlGlitch() {
    final fallback = source.baseUrl ?? '';
    try {
      final value = _extensionCall<String>('baseUrl', fallback).trim();
      final uri = Uri.tryParse(value);
      if (uri != null &&
          (uri.scheme == 'https' || uri.scheme == 'http') &&
          uri.host.isNotEmpty &&
          uri.userInfo.isEmpty) {
        return value;
      }
    } catch (_) {}
    return fallback;
  }

  late JavascriptRuntime runtime;
  @override
  late Source source;
  bool _isInitialized = false;
  bool _hasRuntime = false; // GLITCH
  late JsDomSelector _jsDomSelector;

  JsExtensionService(this.source);

  // GLITCH
  Future<MManga> getDetailGlitch(String url, List<String> known) async =>
      MManga.fromJson(
        await _extensionCallAsync(
          'getDetail(${jsonEncode(url)},${jsonEncode({'known': known})})',
        ),
      );

  void resetBetweenCallsGlitch() {
    if (_isInitialized) _jsDomSelector.dispose();
  }

  void prepareRuntimeGlitch() { // GLITCH
    if (_hasRuntime) return;
    runtime = JavascriptRuntimeGlitch();
    JsHttpClient(runtime).init();
    _jsDomSelector = JsDomSelector(runtime)..init();
    JsUtils(runtime).init();
    JsVideosExtractors(runtime).init();
    JsPreferences(runtime, source).init();
    final sourceJson = jsonEncode(source.toMSource().toJson());

    runtime.evaluate('''
class MProvider {
    get source() {
        return $sourceJson;
    }
    get supportsLatest() {
        throw new Error("supportsLatest not implemented");
    }
    getHeaders(url) {
        throw new Error("getHeaders not implemented");
    }
    async getPopular(page) {
        throw new Error("getPopular not implemented");
    }
    async getLatestUpdates(page) {
        throw new Error("getLatestUpdates not implemented");
    }
    async search(query, page, filters) {
        throw new Error("search not implemented");
    }
    async getDetail(url) {
        throw new Error("getDetail not implemented");
    }
    async getPageList() {
        throw new Error("getPageList not implemented");
    }
    async getVideoList(url) {
        throw new Error("getVideoList not implemented");
    }
    async getHtmlContent(name, url) {
        throw new Error("getHtmlContent not implemented");
    }
    async cleanHtmlContent(html) {
        throw new Error("cleanHtmlContent not implemented");
    }
    getFilterList() {
        throw new Error("getFilterList not implemented");
    }
    getSourcePreferences() {
        throw new Error("getSourcePreferences not implemented");
    }
}
async function jsonStringify(fn) {
    return JSON.stringify(await fn());
}
''');
    _hasRuntime = true; // GLITCH
  }

  void _init() {
    if (_isInitialized) return;
    prepareRuntimeGlitch();
    // evaluate() reports a failure by returning a result with isError set; it
    // does not throw. Ignoring that meant a source which failed to evaluate
    // still set _isInitialized, so `extention` was never created and every
    // later call answered its default. That is what "Video list is empty"
    // was: not an empty list from the source, but a source that never loaded.
    // See #873.
    final result = runtime.evaluate('''${source.sourceCode}
var extention = new DefaultExtension();
''');
    if (result.isError) dispose(); // GLITCH
    _throwIfError(result, 'loading the source');
    _isInitialized = true;
  }

  @override
  void dispose() {
    // GLITCH
    if (!_hasRuntime) return;
    _jsDomSelector.dispose();
    runtime.dispose(); // GLITCH
    _hasRuntime = false;
    _isInitialized = false;
  }

  @override
  Map<String, String> getHeaders() {
    return _extensionCall<Map>(
      'getHeaders(${jsonEncode(source.baseUrl ?? '')})',
      {},
    ).toMapStringString!;
  }

  @override
  bool get supportsLatest {
    return _extensionCall<bool>('supportsLatest', true);
  }

  @override
  String get sourceBaseUrl {
    return sourceBaseUrlGlitch(); // GLITCH
  }

  @override
  Future<MPages> getPopular(int page) async {
    return MPages.fromJson(await _extensionCallAsync('getPopular($page)'));
  }

  @override
  Future<MPages> getLatestUpdates(int page) async {
    return MPages.fromJson(
      await _extensionCallAsync('getLatestUpdates($page)'),
    );
  }

  @override
  Future<MPages> search(String query, int page, List<dynamic> filters) async {
    return MPages.fromJson(
      await _extensionCallAsync(
        'search(${jsonEncode(query)},$page,${jsonEncode(filterValuesListToJson(filters))})',
      ),
    );
  }

  @override
  Future<MManga> getDetail(String url) async {
    return MManga.fromJson(
      await _extensionCallAsync('getDetail(${jsonEncode(url)})'),
    );
  }

  @override
  Future<List<PageUrl>> getPageList(String url) async {
    final pages = LinkedHashSet<PageUrl>(
      equals: (a, b) => a.url == b.url,
      hashCode: (p) => p.url.hashCode,
    );

    for (final e in await _extensionCallAsync<List>(
      'getPageList(${jsonEncode(url)})',
    )) {
      if (e != null) {
        final page = e is String
            ? PageUrl(e.trim())
            : PageUrl.fromJson((e as Map).toMapStringDynamic!);
        pages.add(page);
      }
    }

    return pages.toList();
  }

  @override
  Future<List<Video>> getVideoList(String url) async {
    final videos = LinkedHashSet<Video>(
      equals: (a, b) => a.url == b.url && a.originalUrl == b.originalUrl,
      hashCode: (v) => Object.hash(v.url, v.originalUrl),
    );

    for (final element in await _extensionCallAsync<List>(
      'getVideoList(${jsonEncode(url)})',
    )) {
      if (element['url'] != null && element['originalUrl'] != null) {
        videos.add(Video.fromJson(element));
      }
    }
    return videos.toList();
  }

  @override
  Future<String> getHtmlContent(String name, String url) async {
    _init();
    final res = (await Future.value( // GLITCH
      await runtime.evaluateAsync(
        'jsonStringify(() => extention.getHtmlContent(${jsonEncode(name)}, ${jsonEncode(url)}))',
      ),
    )).stringResult;
    return res;
  }

  @override
  Future<String> cleanHtmlContent(String html) async {
    _init();
    final res = (await Future.value( // GLITCH
      await runtime.evaluateAsync(
        'jsonStringify(() => extention.cleanHtmlContent(${jsonEncode(html)}))',
      ),
    )).stringResult;
    return res;
  }

  @override
  FilterList getFilterList() {
    List<dynamic> list;

    try {
      list = fromJsonFilterValuesToList(_extensionCall('getFilterList()', []));
    } catch (_) {
      list = [];
    }

    return FilterList(list);
  }

  @override
  List<SourcePreference> getSourcePreferences() {
    return _extensionCall(
      'getSourcePreferences()',
      [],
    ).map((e) => SourcePreference.fromJson(e)..sourceId = source.id).toList();
  }

  T _extensionCall<T>(String call, T def) {
    _init();

    final res = runtime.evaluate('JSON.stringify(extention.$call)');
    if (res.isError) {
      // A source that simply does not implement an optional method is not a
      // failure, and falling back is the whole point of `def`. Anything else
      // is a real error and used to arrive as a JSON parse failure, or as
      // silence when def was non-null.
      if (_isNotImplemented(res) && def != null) return def;
      _throwIfError(res, call);
    }

    try {
      return jsonDecode(res.stringResult) as T;
    } catch (_) {
      if (def != null) return def;
      rethrow;
    }
  }

  Future<T> _extensionCallAsync<T>(String call) async {
    _init();

    final evaluated = await runtime.evaluateAsync(
      'jsonStringify(() => extention.$call)',
    );
    _throwIfError(evaluated, call);

    final promised = evaluated; // GLITCH
    _throwIfError(promised, call);

    return jsonDecode(promised.stringResult) as T;
  }

  /// Turns a failed evaluation into an error that says what the source
  /// actually reported.
  ///
  /// Without this the message reaching the reader is either nothing at all or
  /// a JSON parse failure, neither of which says which source broke or why.
  void _throwIfError(JsEvalResult result, String what) {
    if (!result.isError) return;
    throw Exception(
      jsExtensionErrorMessage(
        sourceName: source.name ?? 'unknown',
        whileDoing: what,
        reported: result.stringResult,
      ),
    );
  }

  /// Whether this is the base class saying the source does not implement
  /// something, rather than the source going wrong.
  bool _isNotImplemented(JsEvalResult result) =>
      isNotImplementedError(result.stringResult);
}
