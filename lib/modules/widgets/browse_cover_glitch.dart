import 'package:mangayomi/eval/model/m_manga.dart';
import 'package:mangayomi/models/manga.dart';

String browseCoverUrlGlitch(MManga? item, Manga? saved) {
  for (final url in [
    saved?.customCoverFromTracker,
    item?.imageUrl,
    saved?.imageUrl,
  ]) {
    if (url != null && url.trim().isNotEmpty) return url;
  }
  return '';
}
