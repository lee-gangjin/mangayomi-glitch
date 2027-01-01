import 'package:mangayomi/services/upscale/janai_auto_glitch.dart';

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/modules/manga/reader/remote_upscale_glitch.dart';

import '../../../services/upscale/fake_assistant_token_glitch.dart';

final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+ip1sAAAAASUVORK5CYII=',
);

typedef _Seen = ({
  String path,
  String? auth,
  String? contentType,
  Map<String, String> query,
  List<int> body,
});

final _never = Completer<void>().future;

Future<(HttpServer, List<_Seen>)> _serve(String behaviour) async {
  final seen = <_Seen>[];
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  server.listen((request) async {
    final body = await request.fold<List<int>>([], (a, b) => a..addAll(b));
    seen.add((
      path: request.uri.path,
      auth: request.headers.value(HttpHeaders.authorizationHeader),
      contentType: request.headers.contentType?.mimeType,
      query: request.uri.queryParameters,
      body: body,
    ));
    final response = request.response;
    Object? error;
    switch (behaviour) {
      case 'unsupported':
        response.statusCode = 422;
        error = {
          'error': {'code': 'unsupported_mode', 'message': 'no'},
        };
      case 'too_large':
        response.statusCode = 413;
        error = {
          'error': {'code': 'too_large', 'message': 'no'},
        };
      case 'broken':
        response.statusCode = 500;
        error = 'not json';
    }
    if (error != null) {
      response.headers.contentType = ContentType.json;
      response.write(error is String ? error : jsonEncode(error));
    } else if (request.uri.path == '/v1/health') {
      response.headers.contentType = ContentType.json;
      response.write(
        jsonEncode({
          'ok': true,
          'version': '0.1.0',
          'modes': ['realcugan', 'waifu2x'],
        }),
      );
    } else {
      response.headers.contentType = ContentType('image', 'png');
      response.headers.set('X-Width', '1');
      response.headers.set('X-Height', '1');
      if (behaviour.startsWith('janai')) {
        response.headers.set(
          'X-Resolved-Model',
          behaviour == 'janai-invalid-model'
              ? '../escape'
              : 'illustrationjanai',
        );
        response.headers.set(
          'X-Model-Revision',
          behaviour == 'janai-old-revision' ? 'old' : janaiRevisionGlitch,
        );
      }
      response.add(_png);
    }
    await response.close();
  });
  return (server, seen);
}

void main() {
  test('remote concurrency persists through a hundred and clamps out of range values', () {
    for (var n = 1; n <= 100; n++) {
      final config = const RemoteUpscaleConfigGlitch().copyWith(concurrency: n);
      expect(
        RemoteUpscaleConfigGlitch.fromJson(config.toJson()).concurrency,
        n,
      );
    }
    expect(
      RemoteUpscaleConfigGlitch.fromJson({'concurrency': 101}).concurrency,
      100,
    );
    expect(
      const RemoteUpscaleConfigGlitch().copyWith(concurrency: 0).concurrency,
      1,
    );
  });
  late Directory dir;
  test('remote model option survives JSON and rejects unknown modes', () {
    final config = RemoteUpscaleConfigGlitch.fromJson(
      const RemoteUpscaleConfigGlitch(mode: 6).toJson(),
    );
    expect(config.mode, 5);
    expect(RemoteUpscaleConfigGlitch.fromJson({'mode': 9}).mode, 0);
    expect(RemoteUpscaleConfigGlitch.fromJson({}).mode, 0);
  });

  test('health and upscale deadlines cover stalled response bodies', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      await request.drain<void>();
      request.response.write('{');
      await request.response.flush();
    });
    final url = 'http://127.0.0.1:${server.port}';
    await expectLater(
      remoteUpscaleHealthGlitch(
        url,
        '',
        timeout: const Duration(milliseconds: 150),
      ),
      throwsException,
    );
    final status = await remoteUpscaleProcessGlitch(
      ('${dir.path}/page', '${dir.path}/output', 1, 3, url, '', 'png', 2000000),
      _never,
      timeout: const Duration(milliseconds: 150),
    );
    expect(status, remoteUpscaleFailedGlitch);
    expect(File('${dir.path}/output').existsSync(), false);
  });

  test(
    'cancellation aborts a stalled upscale without writing output',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((request) async {
        await request.drain<void>();
        request.response.headers.contentType = ContentType('image', 'png');
        request.response.add([1, 2]);
        await request.response.flush();
      });
      final cancel = Completer<void>();
      final result = remoteUpscaleProcessGlitch((
        '${dir.path}/page',
        '${dir.path}/output',
        1,
        3,
        'http://127.0.0.1:${server.port}',
        '',
        'png',
        2000000,
      ), cancel.future);
      await Future<void>.delayed(const Duration(milliseconds: 100));
      cancel.complete();
      expect(
        await result.timeout(const Duration(seconds: 2)),
        remoteUpscaleFailedGlitch,
      );
      expect(File('${dir.path}/output').existsSync(), false);
    },
  );

  test('health rejects oversized chunked bodies', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      request.response.write('x' * (64 * 1024 + 1));
      await request.response.close();
    });
    await expectLater(
      remoteUpscaleHealthGlitch('http://127.0.0.1:${server.port}', ''),
      throwsA(isA<HttpException>()),
    );
  });

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('remote-upscale-glitch');
    await File('${dir.path}/page').writeAsBytes(_png);
  });
  tearDown(() => dir.delete(recursive: true));

  test('JaNai pins the classifier and caches the selected model', () async {
    final (server, seen) = await _serve('janai-color');
    addTearDown(() => server.close(force: true));
    for (final mode in [5, 6]) {
      final target = '${dir.path}/auto-$mode.png';
      expect(
        await remoteUpscaleProcessGlitch((
          '${dir.path}/page',
          target,
          1,
          mode,
          'http://127.0.0.1:${server.port}',
          '',
          'png',
          2000000,
        ), _never),
        1,
      );
      expect(seen.last.query['mode'], 'janai');
      expect(seen.last.query['model_revision'], janaiRevisionGlitch);
      final cached = await cachedJaNaiOutputGlitch(target);
      expect(cached?.path, janaiOutputPathGlitch(target, 'illustrationjanai'));
      expect(await cached!.readAsBytes(), _png);
      expect(await File(target).exists(), isFalse);
    }
  });

  test(
    'JaNai refuses unversioned, incompatible or unsafe model responses',
    () async {
      for (final behaviour in [
        'ok',
        'janai-old-revision',
        'janai-invalid-model',
      ]) {
        final (server, _) = await _serve(behaviour);
        addTearDown(() => server.close(force: true));
        final target = '${dir.path}/$behaviour.png';
        expect(
          await remoteUpscaleProcessGlitch((
            '${dir.path}/page',
            target,
            1,
            5,
            'http://127.0.0.1:${server.port}',
            '',
            'png',
            2000000,
          ), _never),
          -3,
        );
        expect(await cachedJaNaiOutputGlitch(target), isNull);
      }
    },
  );

  test('posts the page with the mode name and token, writes the PNG', () async {
    final (server, seen) = await _serve('ok');
    addTearDown(() => server.close(force: true));
    final base = 'http://127.0.0.1:${server.port}';
    final status = await remoteUpscaleProcessGlitch((
      '${dir.path}/page',
      '${dir.path}/out.png',
      7,
      3,
      '$base/',
      'secret',
      'jpeg',
      2000000,
    ), _never);
    expect(status, 1);
    expect(await File('${dir.path}/out.png').readAsBytes(), _png);
    expect(await File('${dir.path}/out.png.part').exists(), false);
    expect(seen.single.path, '/v1/upscale');
    expect(seen.single.auth, 'Bearer secret');
    expect(seen.single.contentType, 'application/octet-stream');
    expect(seen.single.query['mode'], 'realcugan');
    expect(seen.single.query['scale'], '2');
    expect(seen.single.query['format'], 'jpeg');
    expect(seen.single.query['quality'], '92');
    expect(seen.single.query['max_pixels'], isNull);
    expect(seen.single.body, _png);
    await remoteUpscaleProcessGlitch((
      '${dir.path}/page',
      '${dir.path}/out2.png',
      7,
      3,
      base,
      '',
      'webp',
      0,
    ), _never);
    expect(seen.last.query['format'], 'webp');
    expect(seen.last.query['quality'], '90');
    expect(seen.last.query.containsKey('max_pixels'), isFalse);
    expect(remoteUpscaleQualityForGlitch('avif'), 70);
    expect(remoteUpscaleQualityForGlitch('png'), 92);
  });

  test(
    'uploads the raw file across chunk boundaries and reuses the connection',
    () async {
      final (server, seen) = await _serve('ok');
      addTearDown(() => server.close(force: true));
      for (final length in [131071, 131072, 131073]) {
        final bytes = List.generate(length, (i) => i % 251);
        await File('${dir.path}/page').writeAsBytes(bytes);
        expect(
          await remoteUpscaleProcessGlitch((
            '${dir.path}/page',
            '${dir.path}/out.png',
            1,
            3,
            'http://127.0.0.1:${server.port}',
            '',
            'png',
            2000000,
          ), _never),
          1,
        );
        expect(seen.last.body, bytes);
      }
      expect(seen.map((s) => s.auth).toSet(), hasLength(1));
    },
  );

  test('uploads in call order without waiting for earlier inference', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final seen = <int>[];
    final both = Completer<void>();
    server.listen((request) async {
      final bytes = await request.fold<List<int>>([], (a, b) => a..addAll(b));
      seen.add(bytes.first);
      if (seen.length == 2 && !both.isCompleted) both.complete();
      await both.future;
      request.response.add(_png);
      await request.response.close();
    });
    final results = <Future<int>>[];
    try {
      for (final i in [1, 2]) {
        final source = File('${dir.path}/ordered-$i')
          ..writeAsBytesSync(List.filled(i == 1 ? 1024 * 1024 : 1, i));
        results.add(
          remoteUpscaleProcessGlitch((
            source.path,
            '${dir.path}/ordered-$i.png',
            0,
            1,
            'http://127.0.0.1:${server.port}',
            '',
            'png',
            0,
          ), _never),
        );
      }
      expect(await Future.wait(results).timeout(const Duration(seconds: 5)), [
        1,
        1,
      ]);
      expect(seen, [1, 2]);
    } finally {
      if (!both.isCompleted) both.complete();
    }
  });

  test('maps server rejections and outages to engine status codes', () async {
    Future<int> run(String behaviour, {int mode = 1}) async {
      final (server, _) = await _serve(behaviour);
      addTearDown(() => server.close(force: true));
      return remoteUpscaleProcessGlitch((
        '${dir.path}/page',
        '${dir.path}/out.png',
        0,
        mode,
        'http://127.0.0.1:${server.port}',
        '',
        'png',
        0,
      ), _never);
    }

    expect(await run('unsupported'), -3);
    expect(await run('too_large'), -2);
    expect(await run('broken'), remoteUpscaleFailedGlitch);
    expect(await run('ok', mode: 9), -3);
    final closed = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final port = closed.port;
    await closed.close(force: true);
    expect(
      await remoteUpscaleProcessGlitch((
        '${dir.path}/page',
        '${dir.path}/out.png',
        0,
        1,
        'http://127.0.0.1:$port',
        '',
        'png',
        0,
      ), _never),
      remoteUpscaleFailedGlitch,
    );
    expect(await File('${dir.path}/out.png').exists(), false);
  });

  test(
    'health prefers explicit server ceiling and supports older queue capacity',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      var explicit = true;
      server.listen((request) async {
        request.response.headers.contentType = ContentType.json;
        request.response.write(
          jsonEncode({
            'ok': true,
            if (explicit) 'max_concurrency': 2,
            'queue': {'capacity': 3},
          }),
        );
        await request.response.close();
      });
      final url = 'http://127.0.0.1:${server.port}';
      expect((await remoteUpscaleHealthGlitch(url, '')).capacity, 2);
      explicit = false;
      expect((await remoteUpscaleHealthGlitch(url, '')).capacity, 3);
    },
  );

  test('health check reports version and modes, throws otherwise', () async {
    final (server, seen) = await _serve('ok');
    addTearDown(() => server.close(force: true));
    final health = await remoteUpscaleHealthGlitch(
      'http://127.0.0.1:${server.port}',
      't',
    );
    expect(health.version, '0.1.0');
    expect(health.modes, ['realcugan', 'waifu2x']);
    expect(seen.single.path, '/v1/health');
    expect(seen.single.auth, 'Bearer t');
    final (down, _) = await _serve('broken');
    addTearDown(() => down.close(force: true));
    expect(
      remoteUpscaleHealthGlitch('http://127.0.0.1:${down.port}', ''),
      throwsA(isA<HttpException>()),
    );
  });

  test('config defaults to off with no address and round-trips', () async {
    RemoteUpscaleConfigStoreGlitch.fileProvider = () async =>
        File('${dir.path}/glitch_remote_upscale.json');
    RemoteUpscaleConfigStoreGlitch.reset();
    addTearDown(RemoteUpscaleConfigStoreGlitch.reset);
    fakeAssistantTokenGlitch();
    final initial = await RemoteUpscaleConfigStoreGlitch.read();
    expect(initial.enabled, false);
    expect(initial.url, '');
    expect(initial.active, false);
    expect(initial.copyWith(enabled: true).active, false);
    await RemoteUpscaleConfigStoreGlitch.write(
      const RemoteUpscaleConfigGlitch(
        enabled: true,
        url: ' http://10.0.0.2:8787 ',
        token: 'k',
      ),
    );
    RemoteUpscaleConfigStoreGlitch.reset();
    final reloaded = await RemoteUpscaleConfigStoreGlitch.read();
    expect(reloaded.active, true);
    expect(reloaded.url, 'http://10.0.0.2:8787');
    expect(reloaded.token, 'k');
    expect(
      await File('${dir.path}/glitch_remote_upscale.json').readAsString(),
      isNot(contains('token')),
    );
    expect(
      remoteUpscaleEndpointGlitch(reloaded.url, 'v1/upscale').toString(),
      'http://10.0.0.2:8787/v1/upscale',
    );
  });
}
