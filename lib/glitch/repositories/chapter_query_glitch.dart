import 'package:isar_community/isar.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/repositories/db.dart';

Set<int?> chapterIdsForUpdateGlitch(int? id) => id == null
    ? const {}
    : chaptersForMangaGlitch(isar, id).idProperty().findAllSync().toSet();

QueryBuilder<Chapter, Chapter, QAfterWhereClause> chaptersForMangaGlitch(
  Isar db,
  int? id,
) => db.chapters.where().mangaIdEqualToAnyIsRead(id);

List<Chapter> orderChaptersGlitch(List<Chapter> chapters) =>
    chapters..sort((a, b) => a.id!.compareTo(b.id!));

List<Chapter> loadChaptersForMangaGlitch(Isar db, int? id) =>
    orderChaptersGlitch(chaptersForMangaGlitch(db, id).findAllSync());

Stream<List<Chapter>> watchChaptersForMangaGlitch(Isar db, int id) =>
    chaptersForMangaGlitch(
      db,
      id,
    ).watch(fireImmediately: true).map(orderChaptersGlitch);

Chapter? chapterOfSourceGlitch(
  String? source,
  String? lang,
  String url, [
  Isar? db,
]) => (db ?? isar).chapters
    .filter()
    .urlEqualTo(url)
    .manga((m) => m.sourceEqualTo(source).langEqualTo(lang))
    .findFirstSync();
