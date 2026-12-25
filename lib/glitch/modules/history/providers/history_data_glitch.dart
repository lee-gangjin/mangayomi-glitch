import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/main.dart' as app;
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/history.dart';
import 'package:mangayomi/models/manga.dart';

typedef HistoryDataGlitch = ({
  List<History> entries,
  Map<int, Chapter> chapters,
  Map<int, Manga> mangas,
});

final historyDataGlitchProvider = FutureProvider.autoDispose
    .family<HistoryDataGlitch, (ItemType, String)>((ref, key) async {
      ref.watch(_historyRevisionGlitchProvider);
      final db = app.isar;
      final entries = await db.historys
          .filter()
          .chapter(
            (q) => q.manga(
              (q) => q
                  .itemTypeEqualTo(key.$1)
                  .nameContains(key.$2, caseSensitive: false),
            ),
          )
          .findAll();
      return resolveHistoryDataGlitch(db, entries);
    });

Future<HistoryDataGlitch> resolveHistoryDataGlitch(
  Isar db,
  List<History> entries,
) => db.txn(() async {
  final chapters = <int, Chapter>{};
  for (final c in await db.chapters.getAll(
    entries.map((e) => e.chapterId).whereType<int>().toSet().toList(),
  )) {
    if (c != null) chapters[c.id!] = c;
  }
  final mangas = <int, Manga>{};
  for (final m in await db.mangas.getAll(
    chapters.values.map((c) => c.mangaId).whereType<int>().toSet().toList(),
  )) {
    if (m != null) mangas[m.id!] = m;
  }
  return (
    entries: entries
        .where((e) => mangas.containsKey(chapters[e.chapterId]?.mangaId))
        .toList(),
    chapters: chapters,
    mangas: mangas,
  );
});

final _historyRevisionGlitchProvider = StreamProvider.autoDispose<int>(
  (ref) => collectionRevisionsGlitch(ref, [
    app.isar.historys.watchLazy(),
    app.isar.mangas.watchLazy(),
    app.isar.chapters.watchLazy(),
  ]),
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
