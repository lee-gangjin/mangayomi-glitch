import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart';
import 'package:mangayomi/glitch/services/download_engine/assistant_transport_glitch.dart';
import 'package:mangayomi/glitch/services/download_engine/fetch_glitch.dart';
import 'package:mangayomi/glitch/services/download_engine/transport_glitch.dart';
import 'package:mangayomi/glitch/services/upscale/remote_upscale_glitch.dart';
import 'package:mangayomi/models/page.dart';

import '../translate/serve_glitch.dart';

class _Fallback implements DownloadTransportGlitch {
  @override
  bool accepts(DownloadTransferGlitch transfer) => true;
  @override
  Future<void> transfer(
    DownloadTransferGlitch transfer,
    DownloadFetchGlitch fetch,
    void Function(double) progress,
  ) async {}
}

void main() {
  for (final tokenOnly in [false, true]) {
    test(
      'pending probe isolates ${tokenOnly ? 'tokens' : 'servers'} and late completion',
      () async {
        final first = Completer<HttpRequest>();
        final probes = <String>[];
        final jobs = <String>[];
        Future<void> handler(HttpRequest request) async {
          final token = request.headers.value('authorization')!;
          if (request.uri.path == '/v1/health') {
            probes.add(token);
            if (token == 'Bearer A') {
              first.complete(request);
              return;
            }
            request.response.write('{"download_jobs":{"kinds":[]}}');
          } else {
            jobs.add(token);
            request.response.statusCode = 400;
            request.response.write('{}');
          }
          await request.response.close();
        }

        final a = await serveGlitch(handler);
        final b = tokenOnly ? a : await serveGlitch(handler);
        var config = RemoteUpscaleConfigGlitch(
          url: 'http://127.0.0.1:${a.port}',
          token: 'A',
        );
        final assistant = AssistantDownloadTransportGlitch(
          fallbacks: () => [_Fallback()],
          config: () => config,
          log: (_) {},
          network: () => null,
        );
        final dir = await Directory.systemTemp.createTemp('probe');
        addTearDown(() => dir.delete(recursive: true));
        final client = Client();
        addTearDown(client.close);
        final fetch = DownloadFetchGlitch(
          client,
          onCancel: (_) => () {},
          cancelled: () => false,
        );
        Future<void> transfer(int id) => assistant.transfer(
          DownloadTransferGlitch(
            kind: 'video',
            id: id,
            files: [
              PageUrl('https://example.com/$id', fileName: '${dir.path}/$id'),
            ],
          ),
          fetch,
          (_) {},
        );
        final pending = transfer(1);
        final request = await first.future;
        config = RemoteUpscaleConfigGlitch(
          url: 'http://127.0.0.1:${b.port}',
          token: 'B',
        );
        await transfer(2).timeout(const Duration(seconds: 2));
        expect(probes, ['Bearer A', 'Bearer B']);
        request.response.write(
          jsonEncode({
            'download_jobs': {
              'kinds': ['video'],
            },
          }),
        );
        await request.response.close();
        await pending;
        await transfer(3);
        expect(probes, ['Bearer A', 'Bearer B']);
        expect(jobs, ['Bearer A']);
      },
    );
  }
}
