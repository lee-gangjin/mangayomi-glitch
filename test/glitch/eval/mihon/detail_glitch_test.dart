import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/glitch/eval/mihon/detail_glitch.dart';
import 'package:mangayomi/glitch/eval/mihon/failure_glitch.dart';
import 'package:mangayomi/models/manga.dart';

void main() {
  test(
    'restricted chapters preserve the library and expose the status',
    () async {
      for (final status in [401, 403]) {
        final detail = MihonDetailGlitch(
          name: 'remote',
          description: 'public',
          author: 'author',
        );
        await detail.loadChapters(
          () async => throw UnsupportedError('Mihon APK — HTTP $status'),
        );
        final current = Manga(
          name: 'saved',
          link: '/old',
          lastUpdate: 37,
          source: 'test',
          author: null,
          artist: null,
          genre: null,
          imageUrl: null,
          lang: 'ko',
          status: Status.unknown,
          description: null,
          sourceId: 1,
        );
        detail.mergePublicDetails(current);
        expect(current.name, 'saved');
        expect(current.link, '/old');
        expect(current.lastUpdate, 37);
        expect(current.description, 'public');
        expect(detail.chapterAccessStatus, status);
        expect(
          detail.chapterAccessError,
          isA<MihonFailureGlitch>().having((e) => e.status, 'status', status),
        );
      }
    },
  );
  test('other errors remain visible', () async {
    await expectLater(
      MihonDetailGlitch().loadChapters(
        () async => throw UnsupportedError('HTTP 500'),
      ),
      throwsUnsupportedError,
    );
  });
}
