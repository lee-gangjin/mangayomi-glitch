import 'dart:async';
import 'dart:isolate';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/eval/javascript/service.dart';
import 'package:mangayomi/eval/model/filter.dart';
import 'package:mangayomi/eval/model/m_manga.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/services/isolate_service.dart';
import 'package:mangayomi/services/http/m_client.dart' as bridge;
import 'package:mangayomi/glitch/services/isolate_service_glitch.dart';

void workerEntry(dynamic data) {
  final port = ReceivePort();
  data.sendPort.send(port.sendPort);
  port.listen((dynamic message) async {
    final reply = message['responsePort'] as SendPort;
    final url = message['url'] as String? ?? '';
    if (message['serviceType'] == 'getBrowseMetadataGlitch') {
      final service = JsExtensionService(message['source'] as Source);
      try {
        reply.send({'success': true, 'data': glitchBrowseMetadata(service)});
      } catch (e) {
        reply.send({'success': false, 'error': e.toString()});
      } finally {
        service.dispose();
      }
      return;
    }
    if (url == 'hang') return;
    if (url == 'crash') Isolate.exit();
    if (url.startsWith('delay:')) {
      await Future<void>.delayed(
        Duration(milliseconds: int.parse(url.substring(6))),
      );
    }
    reply.send({
      'success': true,
      'data': {
        'worker': Isolate.current.hashCode,
        'url': url,
        'cfPort': message['cfPort'],
      },
    });
  });
}

void failedEntry(dynamic data) => Isolate.exit();

void handlerEntry(dynamic data) {
  final port = ReceivePort();
  data.sendPort.send(port.sendPort);
  port.listen((dynamic message) async {
    final reply = message['responsePort'] as SendPort;
    try {
      reply.send({
        'success': true,
        'data': await glitchHandleWorkerRequest(message),
      });
    } catch (e) {
      reply.send({'success': false, 'error': e.toString()});
    }
  });
}

void slowEntry(dynamic data) {
  Future<void>.delayed(
    const Duration(milliseconds: 300),
    () => workerEntry(data),
  );
}

void main() {
  glitchPriorityTests();
  TestWidgetsFlutterBinding.ensureInitialized();
  final source = Source(id: 1)
    ..sourceCodeLanguage = SourceCodeLanguage.javascript;
  GetIsolateServiceGlitch pool({
    int size = 1,
    int timeout = 500,
    void Function(dynamic)? entry,
  }) => GetIsolateServiceGlitch(
    poolSize: size,
    requestTimeout: Duration(milliseconds: timeout),
    entryPoint: entry ?? workerEntry,
  );
  Future<Map> get(
    GetIsolateServiceGlitch p,
    String url, {
    String method = 'getPopular',
    GlitchRequestCancellation? cancel,
  }) => p.get<Map>(
    source: source,
    url: url,
    serviceType: method,
    cancellation: cancel,
  );

  test('queued jobs use the recovered bridge port at dispatch time', () async {
    final previous = bridge.cfPort;
    final p = pool();
    addTearDown(() async {
      await p.stop();
      bridge.cfPort = previous;
    });
    await p.start();
    bridge.cfPort = 10001;
    final busy = get(p, 'delay:200');
    await Future<void>.delayed(const Duration(milliseconds: 20));
    final queued = get(p, 'queued');
    await Future<void>.delayed(const Duration(milliseconds: 20));
    bridge.cfPort = 10002;
    await busy;
    final result = await queued;
    expect(result['cfPort'], 10002);
  });

  test(
    'concurrent cold requests share one bounded pool and can restart',
    () async {
      final p = pool(size: 2);
      addTearDown(p.stop);
      final values = await Future.wait(List.generate(20, (i) => get(p, '$i')));
      expect(values.map((v) => v['worker']).toSet(), hasLength(2));
      expect(values.map((v) => v['url']), List.generate(20, (i) => '$i'));
      await p.stop();
      final restarted = await get(p, 'after');
      expect(restarted['url'], 'after');
    },
  );

  test('foreground passes queued listings, preserves FIFO and drops cancelled work', () async {
    final p = pool();
    addTearDown(p.stop);
    await p.start();
    final first = get(p, 'delay:100');
    await Future<void>.delayed(const Duration(milliseconds: 20));
    final order = <String>[];
    Future<void> request(
      String url,
      String method, [
      GlitchRequestCancellation? cancel,
    ]) async {
      final result = await get(p, url, method: method, cancel: cancel);
      order.add(result['url'] as String);
    }

    final list = request('list', 'getPopular');
    final detail = request('detail', 'getDetail');
    final pages = request('pages', 'getPageList');
    final cancelled = GlitchRequestCancellation();
    final abandoned = request('abandoned', 'getDetail', cancelled);
    final checked = expectLater(
      abandoned,
      throwsA(isA<GlitchRequestCancelled>()),
    );
    await Future<void>.delayed(Duration.zero);
    cancelled.cancel();
    await Future.wait([first, list, detail, pages, checked]);
    expect(order, ['detail', 'pages', 'list']);
  });

  test(
    'timeouts and crashed isolates are replaced before the next request',
    () async {
      final p = pool(timeout: 80);
      addTearDown(p.stop);
      final initial = await get(p, 'before');
      await expectLater(get(p, 'hang'), throwsA(isA<TimeoutException>()));
      final afterTimeout = await get(p, 'after-timeout');
      expect(afterTimeout['worker'], isNot(initial['worker']));
      await expectLater(get(p, 'crash'), throwsA(isA<Exception>()));
      final afterCrash = await get(p, 'after-crash');
      expect(afterCrash['worker'], isNot(afterTimeout['worker']));
    },
  );

  test(
    'stop settles active and queued requests, including startup failure',
    () async {
      final p = pool();
      addTearDown(p.stop);
      await p.start();
      final active = get(p, 'hang');
      final queued = get(p, 'queued');
      final activeCheck = expectLater(active, throwsA(isA<Exception>()));
      final queuedCheck = expectLater(queued, throwsStateError);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await p.stop();
      await Future.wait([activeCheck, queuedCheck]);
      expect((await get(p, 'restarted'))['url'], 'restarted');
      final bad = pool(entry: failedEntry);
      addTearDown(bad.stop);
      await expectLater(get(bad, 'a'), throwsA(isA<Exception>()));
      await bad.stop();
      await expectLater(get(bad, 'b'), throwsA(isA<Exception>()));
    },
  );

  test(
    'an interrupted download frees its worker for the next request',
    () async {
      final p = pool(timeout: 3000);
      addTearDown(p.stop);
      final first = await get(p, 'first');
      final cancel = GlitchRequestCancellation(interruptRunning: true);
      final request = get(
        p,
        'delay:2000',
        cancel: cancel,
        method: 'getHtmlContent',
      );
      await Future<void>.delayed(const Duration(milliseconds: 50));
      cancel.cancel();
      await expectLater(
        request.timeout(const Duration(seconds: 1)),
        throwsA(isNot(isA<TimeoutException>())),
      );
      expect((await get(p, 'next'))['worker'], isNot(first['worker']));
    },
  );

  test(
    'cancelling an active request preserves the operation and the worker',
    () async {
      final p = pool();
      addTearDown(p.stop);
      await p.start();
      final cancellation = GlitchRequestCancellation();
      final request = get(p, 'delay:100', cancel: cancellation);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      cancellation.cancel();
      final result = await request;
      final next = await get(p, 'next');
      expect(next['worker'], result['worker']);
    },
  );

  test(
    'the first request waits for one worker while the rest warm up',
    () async {
      final p = pool(size: 3, timeout: 3000, entry: slowEntry);
      addTearDown(p.stop);
      final watch = Stopwatch()..start();
      final first = await get(p, 'first');
      expect(watch.elapsedMilliseconds, lessThan(700));
      expect(first['url'], 'first');
      await Future<void>.delayed(const Duration(milliseconds: 900));
      final burst = await Future.wait(
        List.generate(9, (i) => get(p, 'delay:50')),
      );
      expect(burst.map((v) => v['worker']).toSet(), hasLength(3));
    },
  );

  test(
    'a burst right after start wakes cold workers instead of queueing',
    () async {
      final p = pool(size: 2, timeout: 3000, entry: slowEntry);
      addTearDown(p.stop);
      await p.start();
      final values = await Future.wait(
        List.generate(4, (i) => get(p, 'delay:400')),
      );
      expect(values.map((v) => v['worker']).toSet(), hasLength(2));
    },
  );

  test(
    'warmUpGlitch starts the pool in the background and is idempotent',
    () async {
      final p = pool(size: 2, timeout: 3000, entry: slowEntry);
      addTearDown(p.stop);
      await Future.wait([
        p.warmUpGlitch(delay: Duration.zero),
        p.warmUpGlitch(delay: Duration.zero),
      ]);
      final watch = Stopwatch()..start();
      expect((await get(p, 'warm'))['url'], 'warm');
      expect(watch.elapsedMilliseconds, lessThan(200));
      await p.warmUpGlitch(delay: Duration.zero);
      expect((await get(p, 'again'))['url'], 'again');
    },
  );

  test('stopping during warm-up leaves a pool that restarts cleanly', () async {
    final p = pool(size: 3, timeout: 3000, entry: slowEntry);
    addTearDown(p.stop);
    await p.start();
    await p.stop();
    final after = await get(p, 'after');
    expect(after['url'], 'after');
    await Future<void>.delayed(const Duration(milliseconds: 700));
    final burst = await Future.wait(
      List.generate(6, (i) => get(p, 'delay:50')),
    );
    expect(burst.map((v) => v['worker']).toSet(), hasLength(3));
  });

  test(
    'the known chapter hint reaches a real QuickJS getDetail only when given',
    () async {
      final p = pool(timeout: 5000, entry: handlerEntry);
      addTearDown(p.stop);
      Source extension(int id, String signature) =>
          Source(id: id, baseUrl: 'https://example.com')
            ..sourceCodeLanguage = SourceCodeLanguage.javascript
            ..sourceCode =
                '''class DefaultExtension extends MProvider {
        async getDetail($signature) {
          const second = arguments[1];
          return {
            name: JSON.stringify([arguments.length, second === undefined ? null : second]),
            link: url,
            chapters: [{name: '1', url: '/1'}],
          };
        }
      }''';
      Future<MManga> detail(Source source, [List<String>? known]) =>
          p.get<MManga>(
            source: source,
            url: '/work',
            serviceType: 'getDetail',
            knownGlitch: known,
          );
      final current = extension(31, 'url, hint');
      expect((await detail(current)).name, '[1,null]');
      expect(
        (await detail(current, ['/c "3"', '/b', '/a'])).name,
        r'[2,{"known":["/c \"3\"","/b","/a"]}]',
      );
      expect((await detail(current)).name, '[1,null]');
      final old = await detail(extension(32, 'url'), ['/c', '/b', '/a']);
      expect(old.link, '/work');
      expect(old.chapters?.single.url, '/1');
    },
  );

  test(
    'real QuickJS metadata crosses an isolate with typed filters and headers',
    () async {
      final p = pool(timeout: 3000);
      addTearDown(p.stop);
      final extension = Source(id: 2, baseUrl: 'https://example.com')
        ..sourceCodeLanguage = SourceCodeLanguage.javascript
        ..sourceCode = r'''class DefaultExtension extends MProvider {
        get supportsLatest() { return false; }
        getHeaders(url) { return {Referer: url, Cookie: 'session=example'}; }
        getFilterList() { return [
          {type_name:'GroupFilter', name:'Group', state:[
            {type_name:'TextFilter', type:'q', name:'Query', state:'initial'}
          ]},
          {type_name:'CheckBox', type:'on', name:'Enabled', value:'yes', state:true}
        ]; }
      }''';
      final metadata = await p.get<BrowseMetadataGlitch>(
        source: extension,
        serviceType: 'getBrowseMetadataGlitch',
      );
      expect(metadata.supportsLatest, false);
      expect(metadata.headers, {
        'Referer': 'https://example.com',
        'Cookie': 'session=example',
      });
      expect(
        ((metadata.filters.first as GroupFilter).state.single as TextFilter)
            .state,
        'initial',
      );
      expect((metadata.filters.last as CheckBoxFilter).state, true);
      final fresh = await p.get<BrowseMetadataGlitch>(
        source: extension,
        serviceType: 'getBrowseMetadataGlitch',
      );
      (metadata.filters.last as CheckBoxFilter).state = false;
      expect((fresh.filters.last as CheckBoxFilter).state, true);
      extension.sourceCode = 'class DefaultExtension extends MProvider {}';
      final empty = await p.get<BrowseMetadataGlitch>(
        source: extension,
        serviceType: 'getBrowseMetadataGlitch',
      );
      expect(empty.filters, isEmpty);
      expect(empty.headers, isEmpty);
      expect(empty.supportsLatest, true);
      extension.sourceCode =
          'class DefaultExtension extends MProvider { syntax error }';
      await expectLater(
        p.get<BrowseMetadataGlitch>(
          source: extension,
          serviceType: 'getBrowseMetadataGlitch',
        ),
        throwsA(anything),
      );
    },
  );
}

void glitchPriorityTests() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final source = Source(id: 1)
    ..sourceCodeLanguage = SourceCodeLanguage.javascript;
  Future<Map> get(GetIsolateServiceGlitch p, String url) =>
      p.get<Map>(source: source, url: url, serviceType: 'getDetail');

  test('a background zone lowers the request priority', () async {
    expect(
      glitchEffectivePriority(null, 'getDetail'),
      GlitchRequestPriority.foreground,
    );
    expect(
      runBackgroundExtensionGlitch(
        () => glitchEffectivePriority(null, 'getDetail'),
      ),
      GlitchRequestPriority.background,
    );
    expect(
      runBackgroundExtensionGlitch(
        () => glitchEffectivePriority(GlitchRequestPriority.foreground, 'x'),
      ),
      GlitchRequestPriority.foreground,
    );
    final p = GetIsolateServiceGlitch(
      poolSize: 1,
      requestTimeout: const Duration(milliseconds: 500),
      handshakeTimeout: const Duration(milliseconds: 500),
      entryPoint: workerEntry,
    );
    addTearDown(p.stop);
    await p.start();
    final first = get(p, 'delay:100');
    await Future<void>.delayed(const Duration(milliseconds: 20));
    final order = <String>[];
    final bg = runBackgroundExtensionGlitch(() => get(p, 'bg'))
        .then((r) => order.add(r['url'] as String));
    final fg = get(p, 'fg').then((r) => order.add(r['url'] as String));
    await Future.wait([first, bg, fg]);
    expect(order, ['fg', 'bg']);
  });

  test('the last idle worker is kept for foreground work', () async {
    final p = GetIsolateServiceGlitch(
      poolSize: 2,
      requestTimeout: const Duration(milliseconds: 1000),
      handshakeTimeout: const Duration(milliseconds: 500),
      entryPoint: workerEntry,
    );
    addTearDown(p.stop);
    await p.start();
    await Future.wait([get(p, 'warm1'), get(p, 'warm2')]);
    final order = <String>[];
    final busy = get(p, 'delay:150');
    await Future<void>.delayed(const Duration(milliseconds: 20));
    final bg = runBackgroundExtensionGlitch(() => get(p, 'bg'))
        .then((r) => order.add(r['url'] as String));
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(order, isEmpty);
    final fg = get(p, 'fg').then((r) => order.add(r['url'] as String));
    await Future.wait([busy, bg, fg]);
    expect(order, ['fg', 'bg']);
    final idle = await runBackgroundExtensionGlitch(() => get(p, 'bg2'));
    expect(idle['url'], 'bg2');
  });

  test('a source returns to the worker that already loaded it', () async {
    final p = GetIsolateServiceGlitch(
      poolSize: 2,
      requestTimeout: const Duration(milliseconds: 1000),
      handshakeTimeout: const Duration(milliseconds: 500),
      entryPoint: workerEntry,
    );
    addTearDown(p.stop);
    await p.start();
    final a = Source(id: 11)
      ..sourceCodeLanguage = SourceCodeLanguage.javascript;
    final b = Source(id: 12)
      ..sourceCodeLanguage = SourceCodeLanguage.javascript;
    Future<Map> call(Source s, String url) =>
        p.get<Map>(source: s, url: url, serviceType: 'getDetail');
    await Future.wait([call(a, 'warm1'), call(b, 'warm2')]);
    final a1 = await call(a, 'a1');
    final b1 = await call(b, 'b1');
    final a2 = await call(a, 'a2');
    final b2 = await call(b, 'b2');
    expect(a1['worker'], a2['worker']);
    expect(b1['worker'], b2['worker']);
    expect(a1['worker'], isNot(b1['worker']));
  });
}
