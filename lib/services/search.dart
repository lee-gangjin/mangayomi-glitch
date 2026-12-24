import 'package:mangayomi/glitch/services/isolate_service_glitch.dart'; // GLITCH
import 'package:mangayomi/eval/model/m_pages.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/repositories/manga_repository.dart';
import 'package:mangayomi/services/isolate_service.dart';
import 'package:mangayomi/services/local_source_page.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
part 'search.g.dart';

@riverpod
Future<MPages?> search(
  Ref ref, {
  required Source source,
  required String query,
  required int page,
  GlitchRequestCancellation? cancellation, // GLITCH
  required List<dynamic> filterList,
}) async {
  if (source.name == "local" && source.lang == "") {
    return localSourcePage(
      (offset, limit) => mangaRepository.searchLocalByItemType(
        source.itemType,
        query,
        offset,
        limit,
      ),
      page,
    );
  }
  return getIsolateService.get<MPages?>(
    cancellation: cancellation, // GLITCH
    query: query,
    filterList: filterList,
    source: source,
    page: page,
    serviceType: 'search',
  // GLITCH
  );
}
