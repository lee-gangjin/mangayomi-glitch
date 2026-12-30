import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/models/video.dart';
import 'package:mangayomi/providers/storage_provider.dart';
import 'package:mangayomi/repositories/db.dart';
import 'package:mangayomi/services/isolate_service.dart';

import '../isolate_pool_glitch_test.dart' show handlerEntry;

void Function(dynamic) _worker(String directory) => (data) async {
  isar = await StorageProvider().initDB(directory);
  handlerEntry(data);
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    final previous = HttpOverrides.current;
    HttpOverrides.global = null;
    addTearDown(() => HttpOverrides.global = previous);
  });

  test(
    'the worker runs three JS requests together and isolates sources',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final received = <(String, String?, String?, int)>[];
      final together = Completer<void>();
      server.listen((request) async {
        received.add((
          request.uri.path,
          request.headers.value('cookie'),
          request.headers.value('x-source'),
          request.connectionInfo!.remotePort,
        ));
        if (received.length == 3) together.complete();
        await together.future;
        request.response.write(request.uri.path);
        await request.response.close();
      });
      final pool = GetIsolateServiceGlitch(
        poolSize: 1,
        entryPoint: _worker(Directory.systemTemp.createTempSync('js-').path),
      );
      addTearDown(pool.stop);
      final url = 'http://127.0.0.1:${server.port}';
      final source = Source(id: 1, baseUrl: url)
        ..sourceCodeLanguage = SourceCodeLanguage.javascript
        ..sourceCode = '''
class DefaultExtension extends MProvider {
  async getVideoList(url) {
    const headers = this.source.id === 1 ? {Cookie:'id=1','X-Source':'one'} : {};
    const get = async path => {
      const r = await new Client().get(url + path, headers);
      return {url:url+r.body, originalUrl:url+r.body, quality:r.body};
    };
    return Promise.all((this.source.id === 1 ? ['/a','/b','/c'] : ['/d']).map(get));
  }
}
''';
      Future<List<Video>> videos() => pool.get<List<Video>>(
        source: source,
        url: url,
        serviceType: 'getVideoList',
      );
      await pool.prepareRuntimeGlitch(source);
      expect(received, isEmpty);
      final first = videos();
      await together.future.timeout(const Duration(seconds: 8));
      expect((await first).map((v) => v.quality), ['/a', '/b', '/c']);
      final ports = received.map((r) => r.$4).toSet();
      expect(ports, hasLength(3));
      await videos();
      expect(received, hasLength(6));
      for (final r in received) {
        expect(r.$2, 'id=1');
        expect(r.$3, 'one');
        expect(ports, contains(r.$4));
      }
      source.id = 2;
      await videos();
      expect(received, hasLength(7));
      final (path, cookie, header, port) = received.last;
      expect((path, cookie, header), ('/d', null, null));
      expect(ports, isNot(contains(port)));
    },
  );
}
