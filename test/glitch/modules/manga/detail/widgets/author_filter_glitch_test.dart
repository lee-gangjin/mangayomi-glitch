import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/eval/model/filter.dart';
import 'package:mangayomi/modules/manga/detail/widgets/author_filter_glitch.dart';

void main() {
  test('author text filter preserves other fields and serializes normally', () {
    final author = TextFilter('author', 'Author', null);
    final title = TextFilter('title', 'Title', null, state: 'kept');
    final filters = [
      title,
      GroupFilter(null, 'Search', [author], null),
    ];
    expect(selectAuthorFilterGlitch(filters, '  Jane Doe  '), true);
    expect(author.state, 'Jane Doe');
    expect(title.state, 'kept');
    final copy = FilterList.fromJson(FilterList(filters).toJson());
    expect((copy.filters.last as GroupFilter).state.single.state, 'Jane Doe');
  });
  test('artist selection uses the existing option index', () {
    final artist = SelectFilter('artist', '그림', 0, [
      SelectFilterOption('All', '', null),
      SelectFilterOption('Jane Doe', '123', null),
    ], null);
    expect(selectAuthorFilterGlitch([artist], 'jane doe'), true);
    expect(artist.state, 1);
    expect(selectAuthorFilterGlitch([artist], 'Other'), false);
    expect(artist.state, 1);
  });
  test('unsupported and empty author do not change unrelated filters', () {
    final title = TextFilter('title', 'Title', null);
    expect(selectAuthorFilterGlitch([title], 'Jane'), false);
    expect(selectAuthorFilterGlitch([title], ' '), false);
    expect(title.state, '');
    final author = TextFilter(null, '작가', null);
    expect(selectAuthorFilterGlitch([author], '작가명'), true);
    expect(author.state, '작가명');
  });
}
