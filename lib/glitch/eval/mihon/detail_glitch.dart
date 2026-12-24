import 'package:mangayomi/eval/model/m_chapter.dart';
import 'package:mangayomi/eval/model/m_manga.dart';
import 'package:mangayomi/models/manga.dart';

import 'failure_glitch.dart';

class MihonDetailGlitch extends MManga {
  MihonDetailGlitch({
    super.name,
    super.link,
    super.artist,
    super.author,
    super.description,
    super.genre,
    super.status,
    super.imageUrl,
  });

  int? chapterAccessStatus;

  Object? chapterFailure;

  Object get chapterAccessError => chapterFailure!;

  Future<void> loadChapters(Future<List<MChapter>> Function() load) async {
    chapterAccessStatus = null;
    chapterFailure = null;
    try {
      chapters = await load();
    } on MihonFailureGlitch catch (error) {
      if (error.status == 401 || error.status == 403) {
        chapterAccessStatus = error.status;
      }
      chapterFailure = error;
      chapters = null;
    } on UnsupportedError catch (error) {
      final status = RegExp(r'HTTP (401|403)$').firstMatch(error.message ?? '');
      if (status == null) rethrow;
      chapterAccessStatus = int.parse(status[1]!);
      chapterFailure = MihonFailureGlitch.http(chapterAccessStatus);
      chapters = null;
    }
  }

  void mergePublicDetails(Manga current) {
    if (description?.trim().isNotEmpty ?? false) {
      current.description = description;
    }
    if (author?.trim().isNotEmpty ?? false) current.author = author;
    if (artist?.trim().isNotEmpty ?? false) current.artist = artist;
    if (genre?.isNotEmpty ?? false) current.genre = genre;
    if (status != null && status != Status.unknown) current.status = status!;
    if (current.imageUrl?.isNotEmpty != true &&
        (imageUrl?.isNotEmpty ?? false)) {
      current.imageUrl = imageUrl;
    }
  }
}
