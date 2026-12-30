import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/eval/javascript/service.dart';
import 'package:mangayomi/eval/lib.dart';
import 'package:mangayomi/eval/model/m_pages.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/services/isolate_service.dart';
import 'package:mangayomi/glitch/services/isolate_service_glitch.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Source source(String code, {int id = 1, String version = '1'}) =>
      Source(id: id, baseUrl: 'https://example.com', lang: 'ko')
        ..sourceCodeLanguage = SourceCodeLanguage.javascript
        ..version = version
        ..sourceCode = code;

  const counting = r'''class DefaultExtension extends MProvider {
    get supportsLatest() { return true; }
    getHeaders(url) { return {Referer: url}; }
    getFilterList() { return []; }
    async getPopular(page) {
      globalThis.__calls = (globalThis.__calls || 0) + 1;
      const doc = new Document("<ul><li class='a'>x</li><li class='a'>y</li></ul>").body;
      const n = doc.select("li.a").length;
      return {list: [{name: String(globalThis.__calls) + ":" + n, link: "/" + page, imageUrl: ""}], hasNextPage: false};
    }
  }''';

  Future<MPages> popular(Source s, int page) async =>
      await glitchHandleWorkerRequest({
        'source': s,
        'serviceType': 'getPopular',
        'page': page,
      }) as MPages;

  test(
    'the runtime survives between calls and the DOM cache is reset',
    () async {
      final s = source(counting);
      expect((await popular(s, 1)).list.single.name, '1:2');
      expect((await popular(s, 2)).list.single.name, '2:2');
      expect((await popular(s, 3)).list.single.name, '3:2');
    },
  );

  test('preparation creates the bridge without running source code', () async {
    final s = source('globalThis.loaded = true;\n$counting', id: 5);
    await glitchHandleWorkerRequest({
      'source': s,
      'serviceType': 'prepareRuntimeGlitch',
    });
    final service = getCachedExtensionService(s) as JsExtensionService;
    final runtime = service.runtime;
    expect(runtime.evaluate('typeof Client').stringResult, 'function');
    expect(runtime.evaluate('typeof loaded').stringResult, 'undefined');
    expect(runtime.evaluate('typeof extention').stringResult, 'undefined');
    expect((await popular(s, 1)).list.single.name, '1:2');
    expect(service.runtime, same(runtime));
    expect(runtime.evaluate('loaded').stringResult, 'true');
  });

  test('a new source version gets a fresh runtime', () async {
    final s = source(counting, id: 2);
    expect((await popular(s, 1)).list.single.name, '1:2');
    final bumped = source(counting, id: 2, version: '2');
    expect((await popular(bumped, 1)).list.single.name, '1:2');
    final edited = source('$counting\n// edited', id: 2, version: '2');
    expect((await popular(edited, 1)).list.single.name, '1:2');
  });

  test('metadata and headers come from the same runtime', () async {
    final s = source(counting, id: 3);
    final metadata = await glitchHandleWorkerRequest({
      'source': s,
      'serviceType': 'getBrowseMetadataGlitch',
    }) as BrowseMetadataGlitch;
    expect(metadata.supportsLatest, isTrue);
    expect(metadata.headers, {'Referer': 'https://example.com'});
    expect(metadata.filters, isEmpty);
    expect((await popular(s, 1)).list.single.name, '1:2');
  });

  test('an unknown service type still throws', () async {
    await expectLater(
      glitchHandleWorkerRequest({
        'source': source(counting, id: 4),
        'serviceType': 'nope',
      }),
      throwsA(isA<Exception>()),
    );
  });
}
