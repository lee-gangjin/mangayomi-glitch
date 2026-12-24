import 'package:mangayomi/eval/model/filter.dart';

List<Map<String, dynamic>> mihonFiltersGlitch(List<dynamic> filters) {
  return [
    for (final filter in filters)
      if (filter is TextFilter)
        {'name': filter.name, 'type': 'TextFilter', 'stateString': filter.state}
      else if (filter is GroupFilter)
        {
          'name': filter.name,
          'type': 'GroupFilter',
          'stateList': mihonFiltersGlitch(filter.state),
        }
      else if (filter is CheckBoxFilter)
        {
          'name': filter.name,
          'type': 'CheckBoxFilter',
          'stateBoolean': filter.state,
        }
      else if (filter is TriStateFilter)
        {
          'name': filter.name,
          'type': 'TriStateFilter',
          'stateInt': filter.state,
        }
      else if (filter is SelectFilter)
        {'name': filter.name, 'type': 'SelectFilter', 'stateInt': filter.state}
      else if (filter is SortFilter)
        {
          'name': filter.name,
          'type': 'SortFilter',
          'stateSort': {
            'ascending': filter.state.ascending,
            'index': filter.state.index,
          },
        },
  ];
}
