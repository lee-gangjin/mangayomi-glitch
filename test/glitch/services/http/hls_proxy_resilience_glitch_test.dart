import 'dart:async';
import 'dart:convert';

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/services/http/hls_proxy.dart';

void main() {
  test('closing a downstream response cancels its upstream request', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final cancelled = Completer<void>();
    server.listen((request) async {
      final upstream = hlsUpstreamRequestGlitch(
        request,
        Uri.parse('https://example.test/video'),
      );
      upstream.abortTrigger!.then((_) => cancelled.complete());
      request.response.write('done');
      await request.response.close();
    });
    final client = HttpClient();
    addTearDown(() async {
      client.close(force: true);
      await server.close(force: true);
    });
    final response = await (await client.getUrl(
      Uri.parse('http://127.0.0.1:${server.port}/'),
    )).close();
    expect(await utf8.decoder.bind(response).join(), 'done');
    await cancelled.future.timeout(const Duration(seconds: 2));
  });

  test('a truncated upstream segment does not close the proxy', () async {
    final upstream = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => upstream.close(force: true));
    upstream.listen((request) async {
      if (request.uri.path.endsWith('.m3u8')) {
        request.response.write('#EXTM3U\n#EXTINF:4,\nseg.ts\n#EXT-X-ENDLIST\n');
        await request.response.close();
        return;
      }
      final socket = await request.response.detachSocket(writeHeaders: false);
      socket.write('HTTP/1.1 200 OK\r\nContent-Length: 10\r\n\r\nabc');
      await socket.close();
    });
    final client = HttpClient();
    addTearDown(() => client.close(force: true));
    final local = await HlsProxyService.instance.createUrl(
      'http://127.0.0.1:${upstream.port}/media.m3u8',
      {},
    );
    Future<HttpClientResponse> get(String url) async =>
        (await client.getUrl(Uri.parse(url))).close();
    final playlist = await utf8.decoder.bind(await get(local)).join();
    final segment = RegExp(
      r'^http\S+',
      multiLine: true,
    ).firstMatch(playlist)!.group(0)!;
    try {
      await (await get(segment)).drain<void>();
    } catch (_) {}
    final again = await get(local);
    expect(again.statusCode, HttpStatus.ok);
    await again.drain<void>();
  });
}
