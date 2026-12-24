import 'package:isar_community/isar.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/repositories/db.dart';

Query<Manga> favoriteQueryGlitch(
  ItemType type, {
  int? categoryId,
  required bool uncategorized,
}) {
  final base = isar.mangas.where().favoriteItemTypeEqualTo(true, type);
  return uncategorized
      ? base
            .filter()
            .group((q) => q.categoriesIsEmpty().or().categoriesIsNull())
            .build()
      : categoryId == null
      ? base.build()
      : base
            .filter()
            .categoriesIsNotEmpty()
            .categoriesElementEqualTo(categoryId)
            .build();
}
