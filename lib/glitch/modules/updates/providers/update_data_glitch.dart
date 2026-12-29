import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/glitch/modules/history/providers/history_data_glitch.dart';
import 'package:mangayomi/main.dart' as app;
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/update.dart';

typedef UpdateDataGlitch = ({
  List<Update> entries,
  Map<int, Chapter> chapters,
  Map<int, Manga> mangas,
});

final updateDataGlitchProvider = FutureProvider.autoDispose
    .family<UpdateDataGlitch, (ItemType, String)>((ref, key) async {
      ref.watch(_updateRevisionGlitchProvider);
      final db = app.isar;
      final ids = await db.mangas
          .filter()
          .itemTypeEqualTo(key.$1)
          .nameContains(key.$2, caseSensitive: false)
          .idProperty()
          .findAll();
      final entries = await db.updates
          .filter()
          .anyOf(ids, (q, int id) => q.mangaIdEqualTo(id))
          .findAll();
      return resolveUpdateDataGlitch(db, entries);
    });

Future<UpdateDataGlitch> resolveUpdateDataGlitch(
  Isar db,
  List<Update> entries,
) => db.txn(() async {
  final chapters = <int, Chapter>{};
  for (final e in entries) {
    if (!e.chapter.isLoaded) await e.chapter.load();
    final c = e.chapter.value;
    if (c != null) chapters[e.id!] = c;
  }
  final mangas = <int, Manga>{};
  for (final m in await db.mangas.getAll(
    chapters.values.map((c) => c.mangaId).whereType<int>().toSet().toList(),
  )) {
    if (m != null) mangas[m.id!] = m;
  }
  return (
    entries: entries
        .where((e) => mangas.containsKey(chapters[e.id]?.mangaId))
        .toList(),
    chapters: chapters,
    mangas: mangas,
  );
});

final _updateRevisionGlitchProvider = StreamProvider.autoDispose<int>(
  (ref) => collectionRevisionsGlitch(ref, [
    app.isar.updates.watchLazy(),
    app.isar.mangas.watchLazy(),
    app.isar.chapters.watchLazy(),
  ]),
);
