import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/io_client.dart';
import 'package:mangayomi/glitch/services/download_engine/fetch_glitch.dart';
import 'package:mangayomi/glitch/models/download_job_glitch.dart';
import 'package:mangayomi/glitch/services/download_engine/transport_glitch.dart';
import 'package:mangayomi/glitch/services/download_manager/download_receipt_glitch.dart';
import 'package:mangayomi/glitch/services/http/request_pace_glitch.dart';
import 'package:mangayomi/models/page.dart';

void main() {
  late HttpServer server;
  late Directory directory;
  late IOClient client;
  late List<String?> ranges;
  late Future<void> Function(HttpRequest) handler;
  final aborts = <void Function()>[];
  var cancelled = false;
  final body = Uint8List.fromList(List.generate(200000, (i) => i % 251));

  DownloadFetchGlitch fetch({Duration stall = const Duration(seconds: 5)}) =>
      DownloadFetchGlitch(
        client,
        cancelled: () => cancelled,
        onCancel: (abort) {
          aborts.add(abort);
          return () => aborts.remove(abort);
        },
        stall: stall,
        pause: (_, {retryAfter}) => Duration.zero,
      );

  String url([String path = '/file']) => 'http://127.0.0.1:${server.port}$path';

  Future<Socket> partial(
    HttpRequest request, {
    int status = 200,
    required Map<String, String> headers,
    required List<int> bytes,
  }) async {
    final socket = await request.response.detachSocket(writeHeaders: false);
    socket.add(
      ascii.encode(
        'HTTP/1.1 $status OK\r\n'
        '${headers.entries.map((e) => '${e.key}: ${e.value}\r\n').join()}'
        '\r\n',
      ),
    );
    socket.add(bytes);
    await socket.flush();
    return socket;
  }

  Future<void> serve(
    HttpRequest request, {
    String etag = '"v1"',
    int? cut,
  }) async {
    final range = request.headers.value('range');
    final match = request.headers.value('if-range') == etag;
    var start = 0;
    if (range != null && match) {
      start = int.parse(RegExp(r'bytes=(\d+)-').firstMatch(range)![1]!);
      request.response.statusCode = 206;
      request.response.headers.set(
        'content-range',
        'bytes $start-${body.length - 1}/${body.length}',
      );
    }
    request.response.headers.set('etag', etag);
    request.response.contentLength = body.length - start;
    if (cut != null) {
      final socket = await partial(
        request,
        status: start > 0 ? 206 : 200,
        headers: {
          'etag': etag,
          'content-length': '${body.length - start}',
          if (start > 0)
            'content-range': 'bytes $start-${body.length - 1}/${body.length}',
        },
        bytes: body.sublist(start, cut),
      );
      socket.destroy();
      return;
    }
    request.response.add(body.sublist(start));
    await request.response.close();
  }

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('fetch-glitch-');
    client = IOClient(HttpClient());
    ranges = [];
    cancelled = false;
    aborts.clear();
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      ranges.add(request.headers.value('range'));
      await handler(request);
    });
  });

  tearDown(() async {
    client.close();
    await server.close(force: true);
    await directory.delete(recursive: true);
  });

  test('a file arrives whole and leaves no staging files', () async {
    handler = serve;
    final target = File('${directory.path}/a.mp4');
    final seen = <int>[];
    await fetch().file(url(), null, target, onBytes: (n, _) => seen.add(n));
    expect(target.readAsBytesSync(), body);
    expect(seen.last, body.length);
    expect(directory.listSync().length, 1);
  });

  test(
    'a validator from the server lands in a folder that did not exist yet',
    () async {
      handler = serve;
      final target = File('${directory.path}/new/a.mp4');
      await fetch().file(url(), null, target);
      expect(target.readAsBytesSync(), body);
      expect(target.parent.listSync().length, 1);
    },
  );

  test('a dropped connection resumes from the bytes already on disk', () async {
    var calls = 0;
    handler = (request) => serve(request, cut: calls++ == 0 ? 80000 : null);
    final target = File('${directory.path}/a.mp4');
    await fetch().file(url(), null, target);
    expect(target.readAsBytesSync(), body);
    expect(ranges.length, 2);
    expect(ranges.first, null);
    expect(ranges.last, startsWith('bytes='));
    expect(
      int.parse(ranges.last!.substring(6, ranges.last!.length - 1)),
      80000,
    );
  });

  test('a later attempt resumes a part left by an earlier one', () async {
    handler = (request) => serve(request, cut: 50000);
    final target = File('${directory.path}/a.mp4');
    await expectLater(fetch().file(url(), null, target), throwsA(anything));
    final held = File('${target.path}.part').lengthSync();
    expect(held, greaterThan(0));
    ranges.clear();
    handler = serve;
    await fetch().file(url('/file?token=new'), null, target);
    expect(target.readAsBytesSync(), body);
    expect(ranges.single, 'bytes=$held-');
  });

  test(
    'ignored Range restarts the file and retains explicit request headers',
    () async {
      var calls = 0;
      handler = (request) async {
        expect(request.headers.value('cookie'), 'session=fixture');
        expect(request.headers.value('referer'), 'fixture');
        if (calls++ == 0) return serve(request, cut: 50000);
        request.response.headers.set('etag', '"v1"');
        request.response.contentLength = body.length;
        request.response.add(body);
        await request.response.close();
      };
      final target = File('${directory.path}/a.mp4');
      await fetch().file(url(), {
        'Cookie': 'session=fixture',
        'Referer': 'fixture',
      }, target);
      expect(ranges, [null, 'bytes=50000-']);
      expect(target.readAsBytesSync(), body);
    },
  );

  test(
    'a changed resource restarts instead of splicing two versions',
    () async {
      handler = (request) => serve(request, cut: 50000);
      final target = File('${directory.path}/a.mp4');
      await expectLater(fetch().file(url(), null, target), throwsA(anything));
      handler = (request) => serve(request, etag: '"v2"');
      await fetch().file(url(), null, target);
      expect(target.readAsBytesSync(), body);
    },
  );

  for (final range in [
    null,
    'bytes 150-199/*',
    'bytes 100-199/*',
    'bytes 150-199/200',
    'bytes 100-149/200',
    'bytes 100-149/150',
    'bytes 100-199/200',
  ]) {
    test('invalid 206 $range cannot replace the complete file', () async {
      final target = File('${directory.path}/a.mp4');
      File('${target.path}.part').writeAsBytesSync(body.take(100).toList());
      File('${target.path}.part.meta-glitch')
          .writeAsStringSync(jsonEncode({'url': url(), 'validator': '"v1"'}));
      handler = (request) async {
        if (ranges.length > 1) return serve(request);
        request.response.statusCode = 206;
        if (range != null) request.response.headers.set('content-range', range);
        if (range == 'bytes 100-149/150') {
          request.response.headers.set('etag', '"v2"');
        }
        request.response.contentLength = 50;
        request.response.add(body.sublist(150, 200));
        await request.response.close();
      };
      final page = PageUrl(url(), fileName: target.path);
      await const DartDownloadTransportGlitch().transfer(
        DownloadTransferGlitch(kind: 'video', files: [page]),
        fetch(),
        (_) {},
      );
      expect(verifiedDownloadFile(page, target), isTrue);
      expect(ranges, ['bytes=100-', null]);
      expect(target.readAsBytesSync(), body);
    });
  }

  test('a refused address asks for a fresh plan', () async {
    handler = (request) async {
      request.response.statusCode = 403;
      await request.response.close();
    };
    await expectLater(
      fetch().bytes(url(), null),
      throwsA(
        isA<DownloadRetryGlitch>().having((e) => e.refresh, 'refresh', true),
      ),
    );
    expect(ranges.length, 1);
  });

  test('a busy server is asked again', () async {
    var calls = 0;
    handler = (request) async {
      if (calls++ < 2) {
        request.response.statusCode = 503;
        await request.response.close();
        return;
      }
      await serve(request);
    };
    expect(await fetch().bytes(url(), null), body);
    expect(calls, 3);
  });

  test('a server error is retried a bounded number of times', () async {
    handler = (request) async {
      request.response.statusCode = 500;
      await request.response.close();
    };
    await expectLater(
      fetch().bytes(url(), null),
      throwsA(isA<HttpException>()),
    );
    expect(ranges.length, 3);
  });

  test('abort while waiting for headers does not wait for a stall', () async {
    final arrived = Completer<void>();
    handler = (request) async => arrived.complete();
    final pending = fetch().bytes(url(), null);
    await arrived.future;
    cancelled = true;
    for (final abort in aborts.toList()) {
      abort();
    }
    await expectLater(
      pending.timeout(const Duration(seconds: 2)),
      throwsA(isA<DownloadCancelledGlitch>()),
    );
    expect(ranges, [null]);
    expect(aborts, isEmpty);
  });

  test('cancel stops the transfer and keeps what arrived', () async {
    final release = Completer<void>();
    handler = (request) async {
      final socket = await partial(
        request,
        headers: {'etag': '"v1"', 'content-length': '${body.length}'},
        bytes: body.sublist(0, 60000),
      );
      await release.future;
      socket.destroy();
    };
    final target = File('${directory.path}/a.mp4');
    final pending = fetch().file(
      url(),
      null,
      target,
      onBytes: (received, _) {
        if (received >= 60000 && !cancelled) {
          cancelled = true;
          scheduleMicrotask(() {
            for (final abort in aborts.toList()) {
              abort();
            }
          });
        }
      },
    );
    await expectLater(pending, throwsA(isA<DownloadCancelledGlitch>()));
    release.complete();
    expect(target.existsSync(), false);
    expect(File('${target.path}.part').existsSync(), true);
    expect(ranges.length, 1);
  });

  test('a silent connection is abandoned', () async {
    final release = Completer<void>();
    var calls = 0;
    handler = (request) async {
      if (calls++ == 0) {
        final socket = await partial(
          request,
          headers: {'content-length': '${body.length}'},
          bytes: body.sublist(0, 10),
        );
        await release.future;
        socket.destroy();
        return;
      }
      await serve(request);
    };
    final data = await fetch(stall: const Duration(milliseconds: 300))
        .bytes(url(), null);
    release.complete();
    expect(data, body);
    expect(calls, 2);
  });

  test(
    'cancellation at the last bytes cannot publish over an existing file',
    () async {
      handler = serve;
      final target = File('${directory.path}/a.mp4')
        ..writeAsBytesSync([9, 8, 7]);
      await expectLater(
        fetch().file(
          url(),
          null,
          target,
          onBytes: (received, total) {
            if (received == total) cancelled = true;
          },
        ),
        throwsA(isA<DownloadCancelledGlitch>()),
      );
      expect(target.readAsBytesSync(), [9, 8, 7]);
      expect(File('${target.path}.part').readAsBytesSync(), body);
    },
  );

  test('a source that limits its own requests also limits downloads', () async {
    handler = (request) async {
      request.response.write('ok');
      await request.response.close();
    };
    final asked = <String>[];
    final paced = DownloadFetchGlitch(
      client,
      cancelled: () => false,
      onCancel: (_) => () {},
      pace: SourcePaceGlitch((url) async {
        asked.add(url.host);
        return ([(1, const Duration(milliseconds: 300))], false);
      }),
    );
    final clock = Stopwatch()..start();
    await Future.wait([for (var i = 0; i < 3; i++) paced.bytes(url(), null)]);
    expect(clock.elapsedMilliseconds, greaterThanOrEqualTo(590));
    expect(asked, ['127.0.0.1']);
  });

  test('a 429 is asked again after the wait the server gave', () async {
    final waits = <Duration?>[];
    var requests = 0;
    handler = (request) async {
      if (++requests == 1) {
        request.response
          ..statusCode = 429
          ..headers.set('retry-after', '7');
      } else {
        request.response.add([1, 2, 3]);
      }
      await request.response.close();
    };
    final bytes = await DownloadFetchGlitch(
      client,
      cancelled: () => false,
      onCancel: (_) => () {},
      pause: (_, {retryAfter}) {
        waits.add(retryAfter);
        return Duration.zero;
      },
    ).bytes(url(), null);
    expect(bytes, [1, 2, 3]);
    expect(waits, [const Duration(seconds: 7)]);
  });
}
