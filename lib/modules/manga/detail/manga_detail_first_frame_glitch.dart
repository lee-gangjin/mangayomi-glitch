import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/repositories/manga_repository.dart';

AsyncValue<Manga?> firstFrameMangaGlitch(
  AsyncValue<Manga?> manga,
  int mangaId,
) => manga.isLoading && !manga.hasValue
    ? AsyncValue.data(mangaRepository.findById(mangaId))
    : manga;
