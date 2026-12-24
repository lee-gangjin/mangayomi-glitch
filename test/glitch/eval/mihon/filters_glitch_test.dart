import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/glitch/eval/mihon/filters_glitch.dart';
import 'package:mangayomi/services/fetch_sources_list.dart';

void main() {
  test('Mihon search forwards top-level switches and nested choices', () {
    final filters = filtersFromJson([
      {'name': 'Hint', 'state': 0},
      {'name': 'Finished', 'state': false},
      {
        'name': 'Drama',
        'state': 2,
        'included': false,
        'ignored': false,
        'excluded': true,
      },
      {
        'name': 'Extra',
        'state': [
          {
            'name': 'Format',
            'state': 1,
            'values': ['All', 'Print'],
          },
          {'name': 'Keyword', 'state': 'test'},
        ],
      },
    ]);
    expect(mihonFiltersGlitch(filters), [
      {'name': 'Finished', 'type': 'CheckBoxFilter', 'stateBoolean': false},
      {'name': 'Drama', 'type': 'TriStateFilter', 'stateInt': 2},
      {
        'name': 'Extra',
        'type': 'GroupFilter',
        'stateList': [
          {'name': 'Format', 'type': 'SelectFilter', 'stateInt': 1},
          {'name': 'Keyword', 'type': 'TextFilter', 'stateString': 'test'},
        ],
      },
    ]);
  });
}
