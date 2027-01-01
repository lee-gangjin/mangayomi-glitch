import 'package:mangayomi/eval/model/filter.dart';

bool selectAuthorFilterGlitch(List<dynamic> filters, String author) {
  final value = author.trim();
  if (value.isEmpty) return false;
  const names = {'author', 'artist', 'writer', '작가', '저자', '아티스트', '글', '그림'};
  for (final filter in filters) {
    if (filter is GroupFilter) {
      if (selectAuthorFilterGlitch(filter.state, value)) return true;
    } else if (filter is TextFilter &&
        (names.contains(filter.type?.trim().toLowerCase()) ||
            names.contains(filter.name.trim().toLowerCase()))) {
      filter.state = value;
      return true;
    } else if (filter is SelectFilter &&
        (names.contains(filter.type?.trim().toLowerCase()) ||
            names.contains(filter.name.trim().toLowerCase()))) {
      final index = filter.values.indexWhere(
        (option) =>
            option is SelectFilterOption &&
            option.name.trim().toLowerCase() == value.toLowerCase(),
      );
      if (index >= 0) {
        filter.state = index;
        return true;
      }
    }
  }
  return false;
}
