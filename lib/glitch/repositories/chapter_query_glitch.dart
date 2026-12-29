import 'package:isar_community/isar.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/repositories/db.dart';

Set<int?> chapterIdsForUpdateGlitch(int? id) => id == null
    ? const {}
    : isar.chapters
          .where()
          .mangaIdEqualToAnyIsRead(id)
          .idProperty()
          .findAllSync()
          .toSet();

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
