import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/repositories/manga_repository.dart';

Manga historyMangaGlitch(Chapter chapter) =>
    mangaRepository.findById(chapter.mangaId ?? -1) ?? chapter.manga.value!;
