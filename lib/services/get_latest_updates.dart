import 'package:mangayomi/glitch/services/isolate_service_glitch.dart'; // GLITCH
import 'package:mangayomi/eval/model/m_pages.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/repositories/manga_repository.dart';
import 'package:mangayomi/services/isolate_service.dart';
import 'package:mangayomi/services/local_source_page.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
part 'get_latest_updates.g.dart';

@riverpod
Future<MPages?> getLatestUpdates(
  Ref ref, {
  required Source source,
  required int page,
  GlitchRequestCancellation? cancellation, // GLITCH
}) async {
  if (source.name == "local" && source.lang == "") {
    return localSourcePage(
      (offset, limit) => mangaRepository.getLocalByItemTypeSortedByDateAdded(
        source.itemType,
        offset,
        limit,
      ),
      page,
    );
  }
  return getIsolateService.get<MPages?>(
    cancellation: cancellation, // GLITCH
    page: page,
    source: source,
    serviceType: 'getLatestUpdates',
  // GLITCH
  );
}
