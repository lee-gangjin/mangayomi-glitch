import 'package:mangayomi/glitch/modules/manga/reader/decoded_page_cache_glitch.dart';
import 'package:mangayomi/glitch/utils/reader_image_residency_glitch.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/modules/manga/reader/reader_pages.dart';
import 'package:mangayomi/services/get_chapter_pages.dart';
import 'package:mangayomi/services/reader/decoded_image_budget.dart';
import 'package:mangayomi/providers/reader_state_provider.dart';

import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/services/reader/u_chap_data_preload.dart';
import 'package:mangayomi/modules/manga/reader/subsampling_scale_image_view/src/min_subsampling_image_view.dart';

import 'upscale_render_glitch_test.dart' show solid;

class _Background extends BackgroundColorState {
  @override
  BackgroundColor build() => BackgroundColor.black;
}

void main() {
  testWidgets('chapter image release preserves another live consumer', (
    tester,
  ) async {
    final image = (await tester.runAsync(() => solid(Colors.red)))!;
    final bytes = (await tester.runAsync(
      () => image.toByteData(format: ui.ImageByteFormat.png),
    ))!;
    image.dispose();
    final owner = Object();
    final provider = MemoryImage(bytes.buffer.asUint8List())
        .retainReaderImageGlitch(owner);
    final key = await provider.obtainKey(ImageConfiguration.empty);
    final stream = provider.resolve(ImageConfiguration.empty);
    ImageInfo? shown;
    final listener = ImageStreamListener((image, _) {
      shown?.dispose();
      shown = image;
    });
    stream.addListener(listener);
    for (var i = 0; i < 200 && shown == null; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
    expect(shown, isNotNull);
    expect(
      PaintingBinding.instance.imageCache.statusForKey(key).keepAlive,
      true,
    );
    releaseReaderImagesGlitch(owner);
    final status = PaintingBinding.instance.imageCache.statusForKey(key);
    expect(status.keepAlive, false);
    expect(status.live, true);
    expect(shown!.image.width, 16);
    stream.removeListener(listener);
    shown!.dispose();
    await tester.pump();
    expect(PaintingBinding.instance.imageCache.statusForKey(key).live, false);
  });

  testWidgets('stream image is released after page and cache disposal', (
    tester,
  ) async {
    final image = (await tester.runAsync(() => solid(Colors.red)))!;
    final bytes = (await tester.runAsync(
      () => image.toByteData(format: ui.ImageByteFormat.png),
    ))!;
    image.dispose();
    final data = UChapDataPreload(
      null,
      null,
      null,
      true,
      bytes.buffer.asUint8List(),
      0,
      null,
      0,
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [backgroundColorStateProvider.overrideWith(_Background.new)],
        child: MaterialApp(
          home: MinSubsamplingImage(
            data: data,
            fit: BoxFit.contain,
            cropBorders: false,
            isHorizontal: false,
            failedToLoadImage: (_) {},
          ),
        ),
      ),
    );
    final decodeDeadline = DateTime.now().add(const Duration(seconds: 20));
    while (data.decodedImage == null &&
        DateTime.now().isBefore(decodeDeadline)) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
    expect(data.decodedImage, isNotNull);
    final probe = data.decodedImage!.clone();
    await tester.pumpWidget(const SizedBox());
    data.decodedImage!.dispose();
    data.decodedImage = null;
    PaintingBinding.instance.imageCache.clear();
    PaintingBinding.instance.imageCache.clearLiveImages();
    await tester.pump();
    final handles = probe.debugGetOpenHandleStackTraces()!;
    expect(handles.length, 1, reason: 'Only the diagnostic clone remains');
    probe.dispose();
  });
  testWidgets('40 pages stay bounded while visible clones and files survive', (
    tester,
  ) async {
    final cache = DecodedImageBudget(maxBytes: 3 * 16 * 16 * 4);
    final image = (await tester.runAsync(() => solid(Colors.red)))!;
    final pages = <UChapDataPreload>[];
    final visible = image.clone();
    for (var i = 0; i < 40; i++) {
      final page = UChapDataPreload(
        null,
        null,
        null,
        true,
        null,
        i,
        null,
        i,
        localImagePath: '/page-$i.png',
      )..decodedImage = image.clone();
      pages.add(page);
      cache.register(page, 16 * 16 * 4, () => releaseDecodedPageGlitch(page));
      expect(
        pages.where((p) => p.decodedImage != null).length,
        lessThanOrEqualTo(3),
      );
    }
    expect(pages.last.decodedImage, isNotNull);
    expect(pages.first.localImagePath, '/page-0.png');
    expect(visible.width, 16);
    for (final page in pages) {
      cache.unregister(page);
      releaseDecodedPageGlitch(page);
    }
    visible.dispose();
    expect(image.debugGetOpenHandleStackTraces()!.length, 1);
    image.dispose();
  });

  testWidgets('stream ownership releases on error and early return', (
    tester,
  ) async {
    final image = (await tester.runAsync(() => solid(Colors.red)))!;
    await withReaderImageGlitch(image.clone(), () async {});
    await expectLater(
      withReaderImageGlitch(image.clone(), () async {
        throw StateError('decode failed');
      }),
      throwsStateError,
    );
    expect(image.debugGetOpenHandleStackTraces()!.length, 1);
    image.dispose();
  });

  test('a split long chapter leaves its neighbours numbered and shared bytes alive', () {
    List<UChapDataPreload> make(int id) {
      final chapter = Chapter(id: id, mangaId: 1, name: 'chapter $id');
      return List.generate(
        500,
        (i) => UChapDataPreload(
          chapter,
          null,
          null,
          true,
          Uint8List(1),
          i,
          null,
          i,
        ),
      );
    }

    final middle = make(2);
    final other = ReaderPages()..initialize(middle);
    final manager = ReaderPages()
      ..initialize(make(1))
      ..join(middle, before: false)
      ..join(make(3), before: false);
    final halves = make(2).take(2).toList();
    manager.replacePage(500, halves);
    expect(manager.remove(2), [...halves, ...middle.skip(1)]);
    expect(
      manager.pages.map((p) => p.pageIndex),
      List.generate(1000, (i) => i),
    );
    expect(halves.every((p) => p.archiveImage == null), isTrue);
    expect(middle.every((p) => p.archiveImage != null), isTrue);
    other.dispose();
    expect(middle.every((p) => p.archiveImage == null), isTrue);
    manager.dispose();
  });

  test('evicting an archive chapter drops its compressed bytes', () async {
    List<UChapDataPreload> chapter(int id) {
      final chapter = Chapter(id: id, mangaId: 1, name: '$id', url: '/$id');
      final model = GetChapterPagesModel(
        path: null,
        pageUrls: [],
        isLocaleList: [],
        archiveImages: [Uint8List(8), Uint8List(8)],
        uChapDataPreload: [],
        localImagePaths: [],
      );
      return model.uChapDataPreload..addAll([
        for (var i = 0; i < 2; i++)
          UChapDataPreload(
            chapter,
            null,
            null,
            true,
            model.archiveImages[i],
            i,
            model,
            i,
          ),
      ]);
    }

    final first = chapter(1);
    final manager = ReaderPages()..initialize(first);
    final later = [
      for (final id in [2, 3]) chapter(id),
    ];
    for (final pages in later) {
      manager.join(pages, before: false);
    }
    manager.remove(1);
    expect(first.first.chapterUrlModel!.archiveImages, isEmpty);
    expect(first.every((page) => page.archiveImage == null), true);
    expect(later.first.first.chapterUrlModel!.archiveImages, hasLength(2));
    expect(manager.pages, hasLength(4));
    manager.dispose();
    expect(later.last.first.chapterUrlModel!.archiveImages, isEmpty);
    final shared = chapter(7);
    final firstReader = ReaderPages()..initialize(shared);
    final secondReader = ReaderPages()..initialize(shared);
    firstReader.dispose();
    expect(shared.first.archiveImage, isNotNull);
    expect(shared.first.chapterUrlModel!.archiveImages, hasLength(2));
    secondReader.dispose();
    expect(shared.first.archiveImage, isNull);
    expect(shared.first.chapterUrlModel!.archiveImages, isEmpty);
  });
}
