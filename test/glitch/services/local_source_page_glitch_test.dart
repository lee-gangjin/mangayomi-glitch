import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/services/local_source_page.dart';

void main() {
  Manga title(String name) => Manga(
    source: 'local',
    author: '',
    artist: '',
    genre: [],
    imageUrl: '',
    lang: '',
    link: name,
    name: name,
    status: Status.unknown,
    description: '',
    sourceId: null,
  );
  for (final count in [0, 1, 49, 50, 51, 100, 101]) {
    test(
      'local pagination ends without losing titles ($count titles)',
      () async {
        final titles = List.generate(count, (i) => title('Title $i'));
        final seen = <String?>[];
        var calls = 0;
        var hasNext = true;
        while (hasNext && calls < 10) {
          final result = await localSourcePage((offset, limit) async {
            expect(offset, calls * 50);
            calls++;
            return titles.skip(offset).take(limit).toList();
          }, calls + 1);
          seen.addAll(result.list.map((title) => title.name));
          hasNext = result.hasNextPage;
        }
        expect(hasNext, isFalse);
        expect(seen, titles.map((title) => title.name));
        expect(calls, count == 0 ? 1 : (count / 50).ceil());
      },
    );
  }

  test('nonpositive page numbers still start at the first title', () async {
    for (final page in [-1, 0]) {
      final result = await localSourcePage((offset, limit) async {
        expect(offset, 0);
        return [title('First')];
      }, page);
      expect(result.list.single.name, 'First');
      expect(result.hasNextPage, isFalse);
    }
  });
}
