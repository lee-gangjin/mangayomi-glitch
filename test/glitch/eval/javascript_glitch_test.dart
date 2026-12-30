import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_qjs/flutter_qjs.dart';
import 'package:flutter_qjs/quickjs/ffi.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html/parser.dart' as html;
import 'package:http/http.dart' as http;
import 'package:mangayomi/eval/javascript/dom_selector.dart';
import 'package:mangayomi/glitch/eval/javascript/runtime_glitch.dart';
import 'package:mangayomi/eval/javascript/service.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/eval/model/filter.dart';

void main() {
  test('WebView base URL follows the current extension setting', () async {
    final service = JsExtensionService(
      Source(id: 37, baseUrl: 'https://sbxh9.com')
        ..sourceCode = '''
      class DefaultExtension extends MProvider {
        get baseUrl() { return new SharedPreferences().get('toki_url'); }
      }
    ''',
    );
    try {
      service.supportsLatest;
      service.runtime.evaluate(
        "SharedPreferences.prototype.get = () => 'https://toki36.com'",
      );
      expect(service.sourceBaseUrl, 'https://toki36.com');
      service.runtime.evaluate(
        "SharedPreferences.prototype.get = () => 'https://toki37.com'",
      );
      expect(service.sourceBaseUrl, 'https://toki37.com');
      expect(service.source.baseUrl, 'https://sbxh9.com');
    } finally {
      service.dispose();
    }
    await Future<void>.delayed(Duration.zero);
  });

  test(
    'unsupported or invalid extension URLs keep the declared base URL',
    () async {
      for (final getter in [
        '',
        "get baseUrl() { throw Error('unavailable'); }",
        'get baseUrl() { return null; }',
        'get baseUrl() { return 37; }',
        "get baseUrl() { return ''; }",
        "get baseUrl() { return '/relative'; }",
        "get baseUrl() { return 'javascript:alert(1)'; }",
        "get baseUrl() { return 'https://'; }",
        "get baseUrl() { return 'https://user:password@example.com'; }",
      ]) {
        final service = JsExtensionService(
          Source(id: 38, baseUrl: 'https://fallback.example')
            ..sourceCode =
                'class DefaultExtension extends MProvider { $getter }',
        );
        try {
          expect(
            service.sourceBaseUrl,
            'https://fallback.example',
            reason: getter,
          );
        } finally {
          service.dispose();
        }
      }
      await Future<void>.delayed(Duration.zero);
    },
  );

  test(
    'standard listings preserve covers, pagination and search filters',
    () async {
      final service = JsExtensionService(
        Source(id: 1, name: 'standard')
          ..sourceCode = '''
      class DefaultExtension extends MProvider {
        getPopular(page) { return {list:[{name:'popular:'+page, link:'/one', imageUrl:'cover'}],hasNextPage:true}; }
        getLatestUpdates(page) { return {list:[{name:'latest:'+page, imageUrl:''}],hasNextPage:false}; }
        search(query,page,filters) { return {list:[{name:JSON.stringify([query,page,filters])}],hasNextPage:false}; }
      }
    ''',
      );
      try {
        final popular = await service.getPopular(2);
        expect(popular.hasNextPage, true);
        expect(popular.list.single.name, 'popular:2');
        expect(popular.list.single.link, '/one');
        expect(popular.list.single.imageUrl, 'cover');
        final latest = await service.getLatestUpdates(3);
        expect(latest.hasNextPage, false);
        expect(latest.list.single.name, 'latest:3');
        expect(latest.list.single.imageUrl, '');
        final filters = [TextFilter(null, 'Tag', null, state: 'x')];
        final search = await service.search('quoted " query', 4, filters);
        expect(jsonDecode(search.list.single.name!), [
          'quoted " query',
          4,
          filterValuesListToJson(filters),
        ]);
      } finally {
        service.dispose();
      }
      await Future<void>.delayed(Duration.zero);
    },
  );

  test('standard listing errors propagate', () async {
    final service = JsExtensionService(
      Source(id: 2, name: 'failure')
        ..sourceCode = '''
      class DefaultExtension extends MProvider {
        getPopular() { throw Error('popular failed'); }
        getLatestUpdates() { throw Error('latest failed'); }
        search() { throw Error('search failed'); }
      }
    ''',
    );
    try {
      for (final call in <String, Future<dynamic> Function()>{
        'popular': () => service.getPopular(1),
        'latest': () => service.getLatestUpdates(1),
        'search': () => service.search('query', 1, []),
      }.entries) {
        await expectLater(
          call.value(),
          throwsA(
            predicate((e) => e.toString().contains('${call.key} failed')),
          ),
        );
      }
    } finally {
      service.dispose();
    }
    await Future<void>.delayed(Duration.zero);
  });

  testWidgets('JS bridge continuations finish without a polling interval', (
    tester,
  ) async {
    final runtime = JavascriptRuntimeGlitch();
    runtime.onMessage('request', (_) => Future.value(3));
    JsEvalResult? result;
    runtime
        .evaluateAsync('''
        (async () => {
          let sum = 0;
          for (let i = 0; i < 12; i++) {
            sum += await sendMessage('request', '[]');
          }
          return sum;
        })()
      ''')
        .then((value) => result = value);
    await tester.pump(Duration.zero);
    expect(result?.stringResult, '36');
    runtime.dispose();
    await tester.pump(Duration.zero);
  });

  test('JS timers and rejected bridge futures settle correctly', () async {
    final runtime = JavascriptRuntimeGlitch();
    runtime.onMessage(
      'fail',
      (_) => Future.error(StateError('request failed')),
    );
    final result = await runtime.evaluateAsync('''
      (async () => {
        await new Promise(resolve => setTimeout(resolve, 1));
        try { await sendMessage('fail', '[]'); }
        catch (error) { return String(error); }
      })()
    ''');
    expect(result.stringResult, contains('request failed'));
    await expectLater(
      runtime.evaluateAsync('Promise.reject(new Error("bad source"))'),
      throwsA(predicate((error) => error.toString().contains('bad source'))),
    );
    runtime.dispose();
    await Future<void>.delayed(Duration.zero);
  });

  test('dispose drains a pending bridge and cancels timers', () async {
    final runtime = JavascriptRuntimeGlitch();
    final response = Completer<String>();
    runtime.onMessage('request', (_) => response.future);
    runtime.evaluate(
      "sendMessage('request', '[]'); setTimeout(() => {}, 60000); void 0",
    );
    runtime.dispose();
    runtime.dispose();
    await Future<void>.delayed(Duration.zero);
    response.complete('done');
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);
    expect(
      JavascriptRuntime.channelFunctionsRegistered,
      isNot(contains(runtime.getEngineInstanceId())),
    );
    expect(() => runtime.evaluate('1'), throwsStateError);
  });

  test('concurrent bridge completions preserve Promise.all ordering', () async {
    final runtime = JavascriptRuntimeGlitch();
    final first = Completer<int>();
    final second = Completer<int>();
    runtime.onMessage(
      'request',
      (args) => args[0] == 0 ? first.future : second.future,
    );
    final result = runtime.evaluateAsync('''
      Promise.all([sendMessage('request', '[0]'), sendMessage('request', '[1]')])
        .then(values => JSON.stringify(values))
    ''');
    second.complete(2);
    await Future<void>.delayed(Duration.zero);
    first.complete(1);
    expect((await result).stringResult, '[1,2]');
    runtime.dispose();
    await Future<void>.delayed(Duration.zero);
  });

  test('DOM reuse is bounded to the last input and clearing releases it', () {
    final parser = DocumentParserGlitch();
    final first = parser.parse('<p>old</p>');
    expect(parser.parse('<p>old</p>'), same(first));
    expect(parser.parse('<p>new</p>').querySelector('p')!.text, 'new');
    expect(parser.parse('<p>old</p>'), isNot(same(first)));
    parser.clear();
    expect(parser.parse('<p>old</p>'), isNot(same(first)));
  });

  test(
    'repeated requests release native runtime and channel registries',
    () async {
      final runtimes = runtimeOpaques.length;
      final channels = JavascriptRuntime.channelFunctionsRegistered.length;
      for (var i = 0; i < 20; i++) {
        final runtime = JavascriptRuntimeGlitch();
        expect(
          (await runtime.evaluateAsync('Promise.resolve($i)')).stringResult,
          '$i',
        );
        runtime.dispose();
        await Future<void>.delayed(Duration.zero);
      }
      expect(runtimeOpaques.length, runtimes);
      expect(JavascriptRuntime.channelFunctionsRegistered.length, channels);
    },
  );

  test('source calls fetch fresh responses and retain DOM and page semantics', () async {
    final source = Source(name: 'fixture')
      ..sourceCodeLanguage = SourceCodeLanguage.javascript
      ..sourceCode = '''
        class DefaultExtension extends MProvider {
          getHeaders() { return {}; }
          async getPageList(url) {
            const html = await sendMessage('fixture_fetch', JSON.stringify([url]));
            const doc = new Document(html);
            const title = doc.selectFirst('h1').text;
            const links = doc.select('a').map(a => a.attr('href'));
            return [title, ...links, links[0]];
          }
        }
      ''';
    final service = JsExtensionService(source);
    service.getHeaders();
    var requests = 0;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final overrides = HttpOverrides.current;
    HttpOverrides.global = null;
    addTearDown(() => HttpOverrides.global = overrides);
    server.listen((request) async {
      requests++;
      request.response.write(
        '<h1>request-$requests</h1><a href="${request.uri.path}/page">page</a>',
      );
      await request.response.close();
    });
    service.runtime.onMessage(
      'fixture_fetch',
      (args) async => (await http.get(
        Uri.parse('http://127.0.0.1:${server.port}${args[0]}'),
      )).body,
    );
    expect((await service.getPageList('/chapter')).map((p) => p.url), [
      'request-1',
      '/chapter/page',
    ]);
    expect((await service.getPageList('/chapter')).map((p) => p.url), [
      'request-2',
      '/chapter/page',
    ]);
    expect(requests, 2);
    service.runtime.onMessage(
      'literal',
      (_) => "Instance of 'Future is just text",
    );
    final literal = await service.runtime.evaluateAsync(
      "Promise.resolve(sendMessage('literal', '[]'))",
    );
    expect(literal.stringResult, "Instance of 'Future is just text");
    final id = service.runtime.getEngineInstanceId();
    service.dispose();
    await Future<void>.delayed(Duration.zero);
    expect(JavascriptRuntime.channelFunctionsRegistered, isNot(contains(id)));
  });

  test('source initialization failures can be disposed and retried', () async {
    final source = Source(name: 'broken')
      ..sourceCode = 'throw new Error("broken init");';
    final service = JsExtensionService(source);
    expect(service.getHeaders, throwsA(isA<Exception>()));
    final failedId = service.runtime.getEngineInstanceId();
    source.sourceCode = 'class DefaultExtension extends MProvider { getHeaders() { return {"ok":"yes"}; } }';
    expect(service.getHeaders(), {'ok': 'yes'});
    service.dispose();
    await Future<void>.delayed(Duration.zero);
    expect(
      JavascriptRuntime.channelFunctionsRegistered,
      isNot(contains(failedId)),
    );
  });

  test('async extension errors propagate for page and HTML methods', () async {
    final service = JsExtensionService(
      Source(name: 'errors')
        ..sourceCode = '''
      class DefaultExtension extends MProvider {
        async getPageList(url) { throw new Error('page failed'); }
        async getHtmlContent(name, url) { throw new Error('html failed'); }
        async cleanHtmlContent(html) { throw new Error('clean failed'); }
      }
    ''',
    );
    await expectLater(
      service.getPageList('/chapter'),
      throwsA(predicate((e) => e.toString().contains('page failed'))),
    );
    await expectLater(
      service.getHtmlContent('name', '/chapter'),
      throwsA(predicate((e) => e.toString().contains('html failed'))),
    );
    await expectLater(
      service.cleanHtmlContent('<p>text</p>'),
      throwsA(predicate((e) => e.toString().contains('clean failed'))),
    );
    service.dispose();
    await Future<void>.delayed(Duration.zero);
  });

  test('report DOM parse and sequential async bridge timings', () async {
    final input =
        '<html><body>${List.generate(2000, (i) => '<a href="/$i">Chapter $i</a>').join()}</body></html>';
    final parser = DocumentParserGlitch();
    parser.parse(input);
    final before = Stopwatch()..start();
    for (var i = 0; i < 30; i++) {
      html.parse(input).querySelector('a');
    }
    before.stop();
    final after = Stopwatch()..start();
    for (var i = 0; i < 30; i++) {
      parser.parse(input).querySelector('a');
    }
    after.stop();
    final times = <int>[];
    for (final runtime in [getJavascriptRuntime(), JavascriptRuntimeGlitch()]) {
      runtime.onMessage('request', (_) => Future.value('fresh'));
      final clock = Stopwatch()..start();
      final result = await runtime.handlePromise(
        await runtime.evaluateAsync('''
        (async () => {
          let values = [];
          for (let i = 0; i < 10; i++) values.push(await sendMessage('request', '[]'));
          return JSON.stringify(values);
        })()
      '''),
      );
      clock.stop();
      expect(jsonDecode(result.stringResult), List.filled(10, 'fresh'));
      times.add(clock.elapsedMicroseconds);
      runtime.dispose();
      await Future<void>.delayed(const Duration(milliseconds: 25));
    }
    debugPrint(
      'DOM 30 lookups: ${before.elapsedMicroseconds} -> ${after.elapsedMicroseconds} us; JS 10 awaits: ${times[0]} -> ${times[1]} us',
    );
  });
}
