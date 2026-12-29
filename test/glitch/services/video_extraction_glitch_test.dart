import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/models/video.dart';
import 'package:mangayomi/services/isolate_service.dart';
import 'package:mangayomi/glitch/services/isolate_service_glitch.dart';

import 'isolate_pool_glitch_test.dart' show handlerEntry;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  for (final language in [
    SourceCodeLanguage.javascript,
    SourceCodeLanguage.dart,
  ]) {
    test(
      '$language video extraction survives concurrent calls and restart',
      () async {
        final source = Source(id: 891, baseUrl: 'http://127.0.0.1', lang: 'en')
          ..sourceCodeLanguage = language
          ..sourceCode = language == SourceCodeLanguage.javascript
              ? '''
class DefaultExtension extends MProvider {
  async getVideoList(url) {
    await new Promise(resolve => setTimeout(resolve, 5));
    const document = new Document('<a href="' + url + '">video</a>');
    return [{url: document.selectFirst('a').attr('href'), originalUrl: url,
      quality: '720p', headers: {Referer: 'fixture', Cookie: 'session=fixture'}}];
  }
}
'''
              : '''
import 'package:mangayomi/bridge_lib.dart';
class Fixture {
  Future<List<MVideo>> getVideoList(String url) async {
    return [MVideo(url, '720p', url,
      headers: {'Referer': 'fixture', 'Cookie': 'session=fixture'})];
  }
}
Fixture main(MSource source) { return Fixture(); }
''';
        final pool = GetIsolateServiceGlitch(
          poolSize: 2,
          entryPoint: handlerEntry,
          requestTimeout: const Duration(seconds: 15),
        );
        addTearDown(pool.stop);
        Future<List<Video>> get(String path) => runBackgroundExtensionGlitch(
          () => pool.get<List<Video>>(
            source: source,
            url: 'http://127.0.0.1/$path',
            serviceType: 'getVideoList',
          ),
        );
        final results = await Future.wait([
          get('one.mp4?token=fixture'),
          get('two.m3u8?token=fixture'),
          get('one.mp4?token=fixture'),
        ]);
        expect(results.map((list) => list.single.url), [
          'http://127.0.0.1/one.mp4?token=fixture',
          'http://127.0.0.1/two.m3u8?token=fixture',
          'http://127.0.0.1/one.mp4?token=fixture',
        ]);
        for (final list in results) {
          expect(list.single.headers, {
            'Referer': 'fixture',
            'Cookie': 'session=fixture',
          });
        }
        await pool.stop();
        expect(
          (await get('after.mp4')).single.url,
          'http://127.0.0.1/after.mp4',
        );
      },
    );
  }
}
