import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/modules/manga/reader/reader_pages.dart';
import 'package:mangayomi/modules/manga/reader/u_chap_data_preload.dart';

mixin ReaderMemoryManagement {
  final preloadManager = ReaderPages();

  List<UChapDataPreload> get pages => preloadManager.pages;

  bool isChapterLoaded(Chapter? chapter) => preloadManager.holds(chapter?.id);
}
