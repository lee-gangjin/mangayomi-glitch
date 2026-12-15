import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/main.dart' as app;
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/providers/storage_provider.dart';
import 'package:mangayomi/services/reader/u_chap_data_preload.dart';
import 'package:mangayomi/modules/manga/reader/image_view_webtoon.dart';
import 'package:mangayomi/modules/manga/reader/utils/webtoon_scroll_physics.dart';
import 'package:mangayomi/glitch/modules/manga/reader/upscale_interaction_glitch.dart';
import 'package:mangayomi/glitch/services/upscale/upscale_engine_glitch.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

class _Paths extends PathProviderPlatform {
  _Paths(this.path);
  final String path;
  @override
  Future<String?> getApplicationSupportPath() async => path;
  @override
  Future<String?> getTemporaryPath() async => path;
}

void main() {
  late Directory directory;
  late Isar db;
  late PathProviderPlatform previous;
  setUpAll(() async => Isar.initializeIsarCore(download: true));
  setUp(() async {
    directory = Directory.systemTemp.createTempSync('webtoon-wheel');
    db = await StorageProvider().initDB(directory.path);
    app.isar = db;
    db.writeTxnSync(() => db.settings.putSync(Settings()));
    previous = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _Paths(directory.path);
  });
  tearDown(() async {
    debugDefaultTargetPlatformOverride = null;
    PathProviderPlatform.instance = previous;
    await db.close(deleteFromDisk: true);
    directory.deleteSync(recursive: true);
  });
  for (final platform in [TargetPlatform.android, TargetPlatform.windows]) {
    testWidgets('webtoon mouse wheel reaches the list on $platform', (
      tester,
    ) async {
      debugDefaultTargetPlatformOverride = platform;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final image = (await tester.runAsync(() async {
        final recorder = ui.PictureRecorder();
        Canvas(recorder).drawRect(
          const Rect.fromLTWH(0, 0, 100, 1000),
          Paint()..color = Colors.red,
        );
        final picture = recorder.endRecording();
        final result = await picture.toImage(100, 1000);
        picture.dispose();
        return result;
      }))!;
      final pages = List.generate(
        4,
        (i) =>
            UChapDataPreload(
                null,
                null,
                null,
                true,
                null,
                i,
                null,
                i,
                localImagePath: '${directory.path}/$i.png',
              )
              ..decodedImage = image.clone()
              ..loadedWidth = 100
              ..loadedHeight = 1000,
      );
      final scroll = ScrollController();
      final downloads = ValueNotifier(false);
      final engine = UpscaleEngineGlitch(
        modelDirectory: (_) async => "test-models",
        pauseNative: (_) {},
        cancelNative: () => 0,
      );
      final dragDetails = <bool>[];
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: NotificationListener<ScrollStartNotification>(
                onNotification: (n) {
                  dragDetails.add(n.dragDetails != null);
                  return false;
                },
                child: UpscaleReaderSurfaceGlitch(
                  engine: engine,
                  backgroundDownloads: downloads,
                  child: ImageViewWebtoon(
                    scrollController: scroll,
                    scrollDirection: Axis.vertical,
                    child: ListView(
                      controller: scroll,
                      scrollCacheExtent: const ScrollCacheExtent.pixels(600),
                      physics: const WebtoonScrollPhysics(),
                      children: [
                        for (final (i, page) in pages.indexed)
                          WebtoonItem(
                            unit: [page],
                            index: i,
                            spread: false,
                            horizontal: false,
                            gap: false,
                            backgroundColor: BackgroundColor.black,
                            onLongPressData: (_) {},
                            onFailedToLoadImage: (_, _) {},
                            onImageLoaded: (_, _, _) {},
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final pointer = TestPointer(1, PointerDeviceKind.mouse);
      final position = tester.getCenter(find.byType(ImageViewWebtoon));
      await tester.sendEventToBinding(pointer.hover(position));
      await tester.sendEventToBinding(pointer.scroll(const Offset(0, 300)));
      await tester.pumpAndSettle();
      expect(scroll.offset, 300);
      expect(dragDetails, [false]);
      expect(find.byType(RawImage), findsWidgets);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      scroll.dispose();
      downloads.dispose();
      image.dispose();
      for (final page in pages) {
        page.decodedImage?.dispose();
      }
    });
  }
}
