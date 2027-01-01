import 'package:isar_community/isar.dart';
import 'package:mangayomi/repositories/db.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/utils/live_sync_url_glitch.dart';

Future<Manga?> browseIdentityGlitch(Manga manga) async {
  final link = manga.link;
  if (link == null || link.isEmpty || manga.source == 'local') return null;
  final candidates = isar.mangas
      .where()
      .itemTypeEqualTo(manga.itemType)
      .filter()
      .langEqualTo(manga.lang)
      .group(
        (q) => manga.sourceId == null
            ? q.sourceIdIsNull().sourceEqualTo(manga.source)
            : q
                  .sourceIdEqualTo(manga.sourceId)
                  .or()
                  .group((q) => q.sourceIdIsNull().sourceEqualTo(manga.source)),
      );
  final exact = await candidates
      .linkEqualTo(link)
      .sortByLastReadDesc()
      .findFirst();
  if (exact != null) return exact;
  final canonical = serverLiveSyncURLGlitch(link);
  if (canonical == null) return null;
  if (canonical != link) {
    final escaped = await candidates
        .linkEqualTo(canonical)
        .sortByLastReadDesc()
        .findFirst();
    if (escaped != null) return escaped;
  }
  for (final candidate in await candidates.sortByLastReadDesc().findAll()) {
    if (serverLiveSyncURLGlitch(candidate.link ?? '') == canonical) {
      return candidate;
    }
  }
  return null;
}
