import 'dart:io';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/glitch/modules/manga/reader/reader_page_size_glitch.dart';
import 'package:mangayomi/services/reader/u_chap_data_preload.dart';
import 'package:super_sliver_list/super_sliver_list.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  late List<UChapDataPreload> pages;

  test(
    '500 unknown pages scan once per batch, late measurements win',
    () async {
      final page = _CountingPage();
      final units = List.generate(500, (_) => <UChapDataPreload>[page]);
      for (var i = 0; i < 500; i++) {
        expect(readerPageAspectGlitch(units, i), isNull);
      }
      expect(page.reads, 1000);
      await Future<void>.value();
      units.last = [
        pages.last
          ..loadedWidth = 10
          ..loadedHeight = 20,
      ];
      page.reads = 0;
      for (var i = 0; i < 500; i++) {
        expect(readerPageAspectGlitch(units, i), 2);
      }
      expect(page.reads, 998);
      await Future<void>.value();
      units.first = [
        pages.first
          ..loadedWidth = 10
          ..loadedHeight = 30,
      ];
      page.reads = 0;
      for (var i = 0; i < 499; i++) {
        expect(readerPageAspectGlitch(units, i), 3);
      }
      expect(readerPageAspectGlitch(units, 499), 2);
      expect(page.reads, 498);
    },
  );

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('reader-size-');
    pages = [];
    for (final (width, height) in [(200, 300), (120, 2000), (600, 200)]) {
      final recorder = ui.PictureRecorder();
      Canvas(recorder).drawColor(Colors.white, BlendMode.src);
      final picture = recorder.endRecording();
      final image = await picture.toImage(width, height);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      picture.dispose();
      final file = File('${directory.path}/${pages.length}.png');
      await file.writeAsBytes(bytes!.buffer.asUint8List());
      pages.add(
        UChapDataPreload(
          Chapter(id: 1, mangaId: 1, name: 'Chapter 1', url: '/1'),
          null,
          null,
          true,
          null,
          pages.length,
          null,
          pages.length,
          localImagePath: file.path,
        ),
      );
    }
  });

  tearDown(() => directory.delete(recursive: true));

  test(
    'reads each real aspect ratio without decoding a full page image',
    () async {
      final sizes = <Size?>[];
      for (final page in pages) {
        sizes.add(
          await prepareReaderPageSizeGlitch(
            page,
            FileImage(File(page.localImagePath!)),
            cropBorders: false,
          ),
        );
        expect(page.decodedImage, isNull);
        expect(page.resolvedFilePath, page.localImagePath);
      }
      expect(sizes, [
        const Size(200, 300),
        const Size(120, 2000),
        const Size(600, 200),
      ]);
    },
  );

  test(
    'split page uses its own rectangle; invalid image remains retryable',
    () async {
      final page = pages.first..srcRect = const Rect.fromLTWH(0, 0, 100, 300);
      expect(
        await prepareReaderPageSizeGlitch(
          page,
          FileImage(File(page.localImagePath!)),
          cropBorders: false,
        ),
        const Size(100, 300),
      );
      final bad = pages.last;
      await File(bad.localImagePath!).writeAsString('not an image');
      await expectLater(
        prepareReaderPageSizeGlitch(
          bad,
          FileImage(File(bad.localImagePath!)),
          cropBorders: false,
        ),
        throwsA(isA<Exception>()),
      );
      expect(bad.loadedWidth, isNull);
    },
  );

  testWidgets(
    'placeholder and loaded image reserve identical space with padding and rotation',
    (tester) async {
      await tester.runAsync(() async {
        for (final page in pages) {
          await prepareReaderPageSizeGlitch(
            page,
            FileImage(File(page.localImagePath!)),
            cropBorders: false,
          );
        }
      });
      for (final rotation in [0, 90, 270]) {
        for (final page in pages) {
          for (final childHeight in [30.0, 1000.0]) {
            await tester.pumpWidget(
              MaterialApp(
                home: SingleChildScrollView(
                  child: Center(
                    child: SizedBox(
                      width: 120,
                      child: stableReaderPageSizeGlitch(
                        page: page,
                        horizontal: false,
                        rotation: rotation,
                        cropBorders: false,
                        child: SizedBox(
                          key: const ValueKey('image'),
                          height: childHeight,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            );
            final aspect = rotation == 0
                ? page.loadedWidth! / page.loadedHeight!
                : page.loadedHeight! / page.loadedWidth!;
            expect(
              tester.getSize(find.byKey(const ValueKey('image'))).height,
              closeTo(120 / aspect, .001),
            );
          }
        }
      }
    },
  );

  testWidgets(
    'previous boundary stays in place when differently sized pages finish loading',
    (tester) async {
      await tester.runAsync(() async {
        for (final page in pages) {
          await prepareReaderPageSizeGlitch(
            page,
            FileImage(File(page.localImagePath!)),
            cropBorders: false,
          );
        }
      });
      final scroll = ScrollController();
      final list = ListController();
      var loaded = false;
      late StateSetter rebuild;
      await tester.pumpWidget(
        MaterialApp(
          home: StatefulBuilder(
            builder: (context, setState) {
              rebuild = setState;
              return SuperListView.builder(
                controller: scroll,
                listController: list,
                itemCount: 5,
                itemBuilder: (_, index) {
                  if (index == 3) {
                    return const SizedBox(
                      key: ValueKey('boundary'),
                      height: 600,
                    );
                  }
                  if (index == 4) return const SizedBox(height: 900);
                  return stableReaderPageSizeGlitch(
                    page: pages[index],
                    horizontal: false,
                    rotation: 0,
                    cropBorders: false,
                    child: SizedBox(
                      height: loaded ? pages[index].loadedHeight : 100,
                    ),
                  );
                },
              );
            },
          ),
        ),
      );
      list.jumpToItem(index: 3, scrollController: scroll, alignment: 0);
      await tester.pumpAndSettle();
      final before = tester.getTopLeft(find.byKey(const ValueKey('boundary')));
      rebuild(() => loaded = true);
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(find.byKey(const ValueKey('boundary'))), before);
      await tester.pumpWidget(const SizedBox());
      scroll.dispose();
      list.dispose();
    },
  );

  testWidgets('page state survives the size becoming known', (tester) async {
    final page = pages.first;
    var created = 0;
    Widget screen() => MaterialApp(
      home: SingleChildScrollView(
        child: stableReaderPageSizeGlitch(
          page: page,
          horizontal: false,
          rotation: 0,
          cropBorders: false,
          child: _Probe(() => created++),
        ),
      ),
    );
    await tester.pumpWidget(screen());
    expect(tester.getSize(find.byType(_Probe)).height, 10);
    await tester.runAsync(
      () => prepareReaderPageSizeGlitch(
        page,
        FileImage(File(page.localImagePath!)),
        cropBorders: false,
      ),
    );
    await tester.pumpWidget(screen());
    expect(tester.getSize(find.byType(_Probe)).height, 800 / (200 / 300));
    expect(created, 1);
  });
}

class _Probe extends StatefulWidget {
  const _Probe(this.onCreate);
  final VoidCallback onCreate;
  @override
  State<_Probe> createState() => _ProbeState();
}

class _ProbeState extends State<_Probe> {
  @override
  void initState() {
    super.initState();
    widget.onCreate();
  }

  @override
  Widget build(BuildContext context) => const SizedBox(height: 10);
}

class _CountingPage extends UChapDataPreload {
  _CountingPage() : super(null, null, null, null, null, 0, null, 0);
  int reads = 0;
  @override
  double? get loadedWidth {
    reads++;
    return super.loadedWidth;
  }
}
