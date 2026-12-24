import 'dart:collection';

import 'package:mangayomi/glitch/modules/manga/reader/decoded_page_cache_glitch.dart';
import 'package:mangayomi/modules/manga/reader/subsampling_scale_image_view/subsampling_scale_image_view.dart'
    show ffiImageDecoder;
import 'package:mangayomi/modules/manga/reader/u_chap_data_preload.dart';

/// How many readers hold a page: its bytes go when the last one lets go.
final _readers = Expando<int>();

/// The pages of the chapters a reader holds, in reading order, as one list.
class ReaderPages {
  final List<UChapDataPreload> _pages = [];
  final Set<UChapDataPreload> _owned = {};
  late final List<UChapDataPreload> pages = UnmodifiableListView(_pages);

  bool holds(int? chapter) => _pages.any((page) => page.chapter?.id == chapter);

  void _retain(Iterable<UChapDataPreload> pages) {
    for (final page in pages) {
      if (_owned.add(page)) _readers[page] = (_readers[page] ?? 0) + 1;
    }
  }

  void _release(UChapDataPreload page) {
    if (_owned.remove(page)) _readers[page] = (_readers[page] ?? 1) - 1;
    if ((_readers[page] ?? 0) > 0) return;
    _readers[page] = null;
    page.archiveImage = null;
    releaseArchiveBytesGlitch(page);
    releaseDecodedPageGlitch(page);
    page.resolvedFilePath = null;
  }

  void _number() {
    for (final (index, page) in _pages.indexed) {
      page.pageIndex = index;
    }
  }

  /// Starts over with the chapter the reader opens on.
  void initialize(List<UChapDataPreload> pages) {
    final kept = pages.toSet();
    _owned.where((page) => !kept.contains(page)).toList().forEach(_release);
    _pages
      ..clear()
      ..addAll(pages);
    _retain(pages);
  }

  /// Puts a chapter before or after the ones held.
  void join(List<UChapDataPreload> pages, {required bool before}) {
    if (pages.isEmpty || holds(pages.first.chapter?.id)) return;
    _pages.insertAll(before ? 0 : _pages.length, pages);
    _retain(pages);
    _number();
  }

  /// Lets a chapter go, with what its pages hold in memory.
  List<UChapDataPreload> remove(int? chapter) {
    final gone = [
      for (final page in _pages)
        if (page.chapter?.id == chapter) page,
    ];
    gone.forEach(_release);
    _pages.removeWhere((page) => page.chapter?.id == chapter); // GLITCH
    _number();
    return gone;
  }

  /// Puts [parts] in place of the page at [index], as when a page is split.
  void replacePage(int index, List<UChapDataPreload> parts) {
    if (index < 0 || index >= _pages.length || parts.isEmpty) return;
    _retain(parts);
    _release(_pages[index]);
    _pages.replaceRange(index, index + 1, parts);
    _number();
  }

  void dispose() {
    _owned.toList().forEach(_release);
    _pages.clear();
    ffiImageDecoder.release();
  }
}
