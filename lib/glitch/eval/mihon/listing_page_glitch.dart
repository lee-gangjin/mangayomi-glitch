import 'dart:math';

import 'package:mangayomi/eval/mihon/models.dart';
import 'package:mangayomi/eval/model/m_manga.dart';
import 'package:mangayomi/eval/model/m_pages.dart';
import 'package:mangayomi/models/manga.dart';


int mihonListingPageGlitch(int page) => max(1, page);

MPages mihonListingGlitch(
  Map<String, dynamic> data,
  ItemType type,
) {
  final pages = MangaPages.fromJson(data, type);
  return MPages(
    list: pages.list
        .map(
          (e) => MManga(
            name: e.title,
            link: e.url,
            artist: e.artist,
            author: e.author,
            description: e.description,
            genre: e.genre,
            status: e.status,
            imageUrl: e.thumbnailUrl,
            chapters: [],
          ),
        )
        .toList(),
    hasNextPage: pages.hasNextPage,
  );
}
