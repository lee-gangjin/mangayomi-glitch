import 'dart:async'; // GLITCH
import 'package:flutter_riverpod/flutter_riverpod.dart'; // GLITCH
import 'package:mangayomi/models/update.dart';
import 'package:mangayomi/models/history.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/repositories/history_repository.dart';
import 'package:mangayomi/repositories/manga_repository.dart';
import 'package:mangayomi/repositories/update_repository.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
part 'isar_providers.g.dart';

@riverpod
Stream<List<History>> getAllHistoryStream(
  Ref ref, {
  required ItemType itemType,
  String search = "",
}) async* {
  yield* historyRepository.watchByItemTypeAndSearch(itemType, search);
}

@Riverpod(keepAlive: true)
class ActiveHistoryItemTypeState extends _$ActiveHistoryItemTypeState {
  @override
  ItemType build() => ItemType.manga;

  void set(ItemType type) => state = type;
}

@riverpod
Stream<List<Update>> getAllUpdateStream(
  Ref ref, {
  required ItemType itemType,
  String search = "",
}) async* {
  // Filtering via .chapter((q) => q.manga(...)) makes Isar walk and fully
  // deserialize the linked Chapter+Manga for every Update row on every watch
  // re-evaluation. Resolving matching manga ids up front (indexed) and
  // filtering Updates by mangaId (also indexed) avoids that link traversal.
  final mangaIdsStream = mangaRepository.watchIdsByItemTypeAndSearch(
    itemType,
    search,
  );

  await for (final mangaIds in mangaIdsStream) {
    yield* updateRepository.watchByMangaIds(mangaIds);
  }
}

// GLITCH
final historyDataGlitchProvider = FutureProvider.autoDispose
    .family<HistoryDataGlitch, (ItemType, String)>((ref, key) async {
      ref.watch(_historyRevisionGlitchProvider);
      return readHistoryData(key);
    });

final _historyRevisionGlitchProvider = StreamProvider.autoDispose<int>(
  (ref) => collectionRevisionsGlitch(ref, watchHistoryChanges()),
);

Stream<int> collectionRevisionsGlitch(Ref ref, List<Stream<void>> changes) {
  final controller = StreamController<int>();
  var revision = 0;
  Timer? timer;
  void changed(void _) {
    timer ??= Timer(const Duration(milliseconds: 150), () {
      timer = null;
      if (!controller.isClosed) controller.add(++revision);
    });
  }

  final subscriptions = [for (final stream in changes) stream.listen(changed)];
  ref.onDispose(() {
    timer?.cancel();
    for (final sub in subscriptions) {
      sub.cancel();
    }
    controller.close();
  });
  return controller.stream;
}

// GLITCH
final updateDataGlitchProvider = FutureProvider.autoDispose
    .family<UpdateDataGlitch, (ItemType, String)>((ref, key) async {
      ref.watch(_updateRevisionGlitchProvider);
      return readUpdateData(key);
    });

final _updateRevisionGlitchProvider = StreamProvider.autoDispose<int>(
  (ref) => collectionRevisionsGlitch(ref, watchUpdateChanges()),
);
