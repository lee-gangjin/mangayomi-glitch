import 'dart:io';
import 'dart:math';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart';
import 'package:mangayomi/glitch/services/http/cloudflare_headers_glitch.dart';
import 'package:mangayomi/glitch/services/http/request_pace_glitch.dart';

void main() {
  const second = Duration(seconds: 1);

  test('no more requests start within a period than declared', () {
    final pace = RequestPaceGlitch([(2, second)]);
    final starts = [for (var i = 0; i < 5; i++) pace.reserve(Duration.zero)];
    expect(starts.map((d) => d.inSeconds), [0, 0, 1, 1, 2]);
    expect(pace.reserve(second * 10), Duration.zero);
  });

  test('every rule holds', () {
    final pace = RequestPaceGlitch([(1, second), (3, second * 10)]);
    final starts = [for (var i = 0; i < 4; i++) pace.reserve(Duration.zero)];
    expect(starts.map((d) => d.inSeconds), [0, 1, 2, 10]);
  });

  test('a rule for no requests holds nothing back', () {
    final pace = RequestPaceGlitch([(0, second * 10), (-1, second)]);
    expect(pace.reserve(Duration.zero), Duration.zero);
    expect(pace.reserve(Duration.zero), Duration.zero);
  });

  test('hosts are asked once and share one limiter', () {
    fakeAsync((time) {
      final asked = <String>[];
      final headers = imageHeadersGlitch(
        SourcePaceGlitch.tie({'Referer': 'a'}, Object(), (url) async {
          asked.add(url.host);
          return (
            url.host == 'free' ? <(int, Duration)>[] : [(1, second)],
            false,
          );
        }),
        {'X': '1'},
      );
      expect(headers, {'Referer': 'a', 'X': '1'});
      final pace = SourcePaceGlitch.of(headers)!;
      final done = <String>[];
      for (final host in ['free', 'free', 'one', 'one', 'two']) {
        pace.wait(Uri.https(host, '/a')).then((_) => done.add(host));
      }
      time.flushMicrotasks();
      expect(done, ['free', 'free', 'one']);
      time.elapse(second * 3);
      expect(done, ['free', 'free', 'one', 'one', 'two']);
      expect(asked, ['free', 'one', 'two']);
    });
  });

  test('covers left out of a limit do not free the pages', () async {
    final asked = <String>[];
    final pace = SourcePaceGlitch((url) async {
      asked.add(url.path);
      return (
        url.path.startsWith('/covers/')
            ? <(int, Duration)>[]
            : [(1, const Duration(milliseconds: 200))],
        false,
      );
    });
    await pace.wait(Uri.https('a', '/covers/1.png'));
    await pace.wait(Uri.https('a', '/covers/2.png'));
    final clock = Stopwatch()..start();
    await pace.wait(Uri.https('a', '/media/1/1.png'));
    await pace.wait(Uri.https('a', '/media/1/2.png'));
    expect(clock.elapsedMilliseconds, greaterThanOrEqualTo(190));
    expect(asked, ['/covers/1.png', '/media/1/1.png']);
  });

  test('sources are asked one after another', () async {
    var active = 0, most = 0;
    Future<(List<(int, Duration)>, bool)> ask(Uri url) async {
      most = max(most, ++active);
      await Future<void>.delayed(const Duration(milliseconds: 5));
      active--;
      return (<(int, Duration)>[], false);
    }

    await Future.wait([
      for (var i = 0; i < 6; i++)
        SourcePaceGlitch(ask).wait(Uri.https('host$i', '/')),
    ]);
    expect(most, 1);
  });

  test('a limit that cannot be read holds nothing back', () {
    fakeAsync((time) {
      final pace = SourcePaceGlitch((_) => throw StateError('unsupported'));
      var done = false;
      pace.wait(Uri.https('a', '/')).then((_) => done = true);
      time.flushMicrotasks();
      expect(done, isTrue);
      expect(SourcePaceGlitch.of({'Referer': 'a'}), isNull);
    });
  });

  test('a failed picture is asked again where its source points', () async {
    final asked = <Uri>[];
    final pace = SourcePaceGlitch(
      (_) async => (const <(int, Duration)>[], false),
      (url) async {
        asked.add(url);
        return url.path == '/alone'
            ? null
            : (Uri.https('backup', url.path), {'Referer': 'b'});
      },
    );
    Future<StreamedResponse> send(Uri url, Map<String, String>? own) async {
      if (url.path == '/ok' || own?['Referer'] == 'b') {
        return StreamedResponse(Stream.value([1]), 200, reasonPhrase: url.host);
      }
      if (url.path == '/missing') {
        return StreamedResponse(const Stream.empty(), 404);
      }
      throw const HttpException('refused');
    }

    Future<String?> from(String path) async => (await SourcePaceGlitch.send(
      pace,
      Uri.https('first', path),
      send,
    )).reasonPhrase;

    expect(await from('/ok'), 'first');
    expect(asked, isEmpty);
    expect(await from('/missing'), 'backup');
    expect(await from('/refused'), 'backup');
    await expectLater(from('/alone'), throwsA(isA<HttpException>()));
    await expectLater(
      SourcePaceGlitch.send(null, Uri.https('first', '/refused'), send),
      throwsA(isA<HttpException>()),
    );
  });

  test('a picture goes where the client of its source sends it', () async {
    final asked = <String>[];
    final pace = SourcePaceGlitch(
      (url) async => (const <(int, Duration)>[], url.host == 'moved'),
      null,
      (url, _) async {
        asked.add(url.path);
        if (url.path == '/a/broken') throw StateError('no picture');
        if (url.path == '/a/made') return (url, <String, String>{}, [7, 8]);
        return url.path == '/a/own'
            ? null
            : (Uri.https('cdn', url.path), {'Referer': 'r'}, null);
      },
    );
    Future<String> from(String host, String path) async {
      final response = await SourcePaceGlitch.send(
        pace,
        Uri.https(host, path),
        (url, own) async => StreamedResponse(
          const Stream.empty(),
          200,
          reasonPhrase: '$url $own',
        ),
      );
      return response.reasonPhrase!;
    }

    expect(await from('plain', '/a/1'), 'https://plain/a/1 null');
    expect(await from('moved', '/a/1'), 'https://cdn/a/1 {Referer: r}');
    var sends = 0;
    final broken = await SourcePaceGlitch.send(
      pace,
      Uri.https('moved', '/a/broken'),
      (url, own) async {
        sends++;
        return StreamedResponse(const Stream.empty(), 200);
      },
    );
    expect((broken.statusCode, sends), (502, 0));
    expect(await Future.wait([from('moved', '/a/2'), from('moved', '/a/2')]), [
      'https://cdn/a/2 {Referer: r}',
      'https://cdn/a/2 {Referer: r}',
    ]);
    final made = await SourcePaceGlitch.send(
      pace,
      Uri.https('moved', '/a/made'),
      (url, own) => throw StateError('asked again'),
    );
    expect(await made.stream.toBytes(), [7, 8]);
    expect(await from('moved', '/a/own'), 'https://moved/a/own null');
    expect(await from('moved', '/a/3'), 'https://moved/a/3 null');
    expect(asked, ['/a/1', '/a/broken', '/a/2', '/a/made', '/a/own']);
  });
}
