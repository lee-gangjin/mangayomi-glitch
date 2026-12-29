import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/eval/javascript/service.dart';
import 'package:mangayomi/models/source.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('optional async method: partial, complete unknown and explicit reset', () async {
    final service = JsExtensionService(
      Source(id: 901)
        ..sourceCode = File(
          'test/glitch/eval/javascript/fixtures/source_read_progress_glitch.js',
        ).readAsStringSync(),
    );
    addTearDown(service.dispose);
    expect(
      await service.setReadProgressGlitch('/book/1', {
        'read': false,
        'page': 3,
        'pages': 10,
      }),
      isTrue,
    );
    var chapter = (await service.getDetail('/series')).chapters!.single;
    expect(chapter.isRead, isFalse);
    expect(chapter.lastPageRead, '3');
    expect(int.parse(chapter.readAt!), greaterThan(0));
    await service.setReadProgressGlitch('/book/1', {
      'read': true,
      'page': 0,
      'pages': 0,
    });
    chapter = (await service.getDetail('/series')).chapters!.single;
    expect(chapter.isRead, isTrue);
    expect(chapter.lastPageRead, '0');
    await service.setReadProgressGlitch('/book/1', {
      'read': false,
      'page': 0,
      'pages': 0,
      'reset': true,
    });
    chapter = (await service.getDetail('/series')).chapters!.single;
    expect(chapter.isRead, isFalse);
    expect(chapter.readAt, isNull);
    await expectLater(
      service.setReadProgressGlitch('/unknown', {
        'read': false,
        'page': 1,
        'pages': 2,
      }),
      completion(isFalse),
    );
  });

  test(
    'old unmodified extension and rejected async method leave host usable',
    () async {
      for (final method in [
        '',
        'async setReadProgress() { await Promise.resolve(); throw Error("offline"); }',
      ]) {
        final service = JsExtensionService(
          Source(id: 902)
            ..sourceCode =
                '''
class DefaultExtension extends MProvider {
  async getDetail(url) { return {name: 'Legacy', link: url, chapters: []}; }
  $method
}
''',
        );
        try {
          final sent = service.setReadProgressGlitch('/book/1', {
            'read': true,
            'page': 0,
            'pages': 0,
          });
          if (method.isEmpty) {
            expect(await sent, isFalse);
          } else {
            await expectLater(sent, completion(isFalse));
          }
          expect((await service.getDetail('/series')).name, 'Legacy');
        } finally {
          service.dispose();
        }
      }
    },
  );
}
