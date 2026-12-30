import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mangayomi/services/http/hls_proxy.dart';

void main() {
  for (final knownLength in [true, false]) {
    test('small chunks stream intact with known length=$knownLength', () async {
      const count = 8192, size = 1024;
      final release = Completer<void>();
      Stream<List<int>> chunks() async* {
        yield [42];
        await release.future;
        for (var i = 0; i < count; i++) {
          yield Uint8List(size)..fillRange(0, size, i % 251);
        }
      }

      final source = MockClient.streaming(
        (_, _) async => http.StreamedResponse(
          chunks(),
          200,
          contentLength: knownLength ? count * size + 1 : null,
        ),
      );
      final cache = HlsPrefetchGlitch(source);
      final uri = Uri.parse('https://cdn.example/segment.ts');
      cache.remember('s', [uri], [30], {});
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((request) async {
        await cache.serve(
          request,
          's',
          uri,
          path: 'segment.ts',
          headers: {},
          contentTypeForPath: (_) => ContentType.binary,
        );
      });
      final client = HttpClient();
      addTearDown(() async {
        if (!release.isCompleted) release.complete();
        cache.forget('s');
        client.close(force: true);
        source.close();
        await server.close(force: true);
      });
      final response = await (await client.getUrl(
        Uri.parse('http://127.0.0.1:${server.port}/'),
      )).close();
      var offset = 0;
      final watch = Stopwatch();
      await for (final chunk in response.timeout(const Duration(seconds: 10))) {
        for (final byte in chunk) {
          final expected = offset == 0 ? 42 : ((offset - 1) ~/ size) % 251;
          if (byte != expected) {
            fail('corrupt byte at $offset: $byte != $expected');
          }
          offset++;
        }
        if (!release.isCompleted) {
          expect(offset, 1);
          watch.start();
          release.complete();
        }
      }
      watch.stop();
      expect(offset, count * size + 1);
      // ignore: avoid_print
      print(
        '8 MiB / 1 KiB chunks, knownLength=$knownLength: ${watch.elapsedMilliseconds} ms',
      );
    });
  }
  test('slow and disconnected readers stop upstream consumption', () async {
    final release = Completer<void>(), cancelled = Completer<void>();
    var produced = 0;
    Stream<List<int>> chunks() async* {
      yield [42];
      await release.future;
      while (!cancelled.isCompleted && produced < 100000) {
        produced++;
        yield Uint8List(1024);
      }
    }

    final source = MockClient.streaming((request, _) async {
      (request as http.AbortableRequest).abortTrigger!.then((_) {
        if (!cancelled.isCompleted) cancelled.complete();
      });
      return http.StreamedResponse(chunks(), 200);
    });
    final cache = HlsPrefetchGlitch(source);
    final uri = Uri.parse('https://cdn.example/slow.ts');
    cache.remember('s', [uri], [30], {});
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final handled = Completer<void>();
    server.listen((request) async {
      try {
        await cache.serve(
          request,
          's',
          uri,
          path: 'slow.ts',
          headers: {},
          contentTypeForPath: (_) => ContentType.binary,
        );
      } finally {
        handled.complete();
      }
    });
    final client = HttpClient();
    addTearDown(() async {
      if (!release.isCompleted) release.complete();
      cache.forget('s');
      client.close(force: true);
      source.close();
      await server.close(force: true);
    });
    final response = await (await client.getUrl(
      Uri.parse('http://127.0.0.1:${server.port}/'),
    )).close();
    final reader = StreamIterator(response);
    expect(await reader.moveNext(), isTrue);
    expect(reader.current, [42]);
    release.complete();
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(produced, lessThan(100000));
    client.close(force: true);
    await reader.cancel();
    await cancelled.future.timeout(const Duration(seconds: 5));
    await handled.future.timeout(const Duration(seconds: 5));
  });
}
