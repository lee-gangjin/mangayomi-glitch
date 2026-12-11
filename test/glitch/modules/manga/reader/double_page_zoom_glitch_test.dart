import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/modules/manga/reader/mixins/reader_zoom_control.dart';
import 'package:mangayomi/modules/manga/reader/widgets/double_page_view.dart';
import 'package:mangayomi/modules/reader_common/mixins/reader_gestures.dart';
import 'package:mangayomi/providers/storage_provider.dart';
import 'package:mangayomi/repositories/db.dart';
import 'package:material_ui/material_ui.dart';
import 'package:photo_view/photo_view.dart';

class _Reader extends ConsumerStatefulWidget {
  const _Reader({super.key});

  @override
  ConsumerState<_Reader> createState() => _ReaderState();
}

class _ReaderState extends ConsumerState<_Reader>
    with TickerProviderStateMixin, ReaderZoomControl<_Reader> {
  final focus = FocusNode();

  @override
  int get currentZoomPageViewIndex => 0;
  @override
  bool get isReverseHorizontalForZoom => false;
  @override
  bool get isDoublePageActiveForZoom => true;
  @override
  int pageViewToActualIndexForZoom(int index) => index;
  @override
  void handlePageNavigationFromZoom({required bool forward}) {}

  @override
  void dispose() {
    focus.dispose();
    disposeZoomControl();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      ReaderKeyboardHandler(
        onZoomIn: () => zoomBy(1.5),
        onZoomOut: () => zoomBy(1 / 1.5),
        onZoomReset: zoomReset,
      ).wrapWithKeyboardListener(
        focusNode: focus,
        child: DoublePageView.paged(
          pages: const [],
          backgroundColor: BackgroundColor.black,
          scrollDirection: Axis.horizontal,
          onControllerChanged: (controller, attached) {
            if (attached) {
              doublePageControllers[0] = controller;
            } else {
              doublePageControllers.remove(0);
            }
          },
          onZoomChanged: (zoomed) => isCurrentPageZoomed = zoomed,
        ),
      );
}

void main() {
  late Directory directory;

  setUpAll(() => Isar.initializeIsarCore(download: false));
  setUp(() async {
    directory = Directory.systemTemp.createTempSync('double-page-zoom-');
    isar = await StorageProvider().initDB(directory.path);
    isar.writeTxnSync(() => isar.settings.putSync(Settings()));
  });
  tearDown(() async {
    await isar.close(deleteFromDisk: true);
    directory.deleteSync(recursive: true);
  });

  for (final key in [
    null,
    LogicalKeyboardKey.digit0,
    LogicalKeyboardKey.numpad0,
    LogicalKeyboardKey.minus,
  ]) {
    testWidgets('spread reset restores zoom state via ${key ?? "controller"}', (
      tester,
    ) async {
      final readerKey = GlobalKey<_ReaderState>();
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(home: _Reader(key: readerKey)),
        ),
      );
      await tester.pumpAndSettle();
      final reader = readerKey.currentState!;
      reader.focus.requestFocus();
      await tester.pump();
      final controller = reader.doublePageControllers[0]!;
      final initialScale = controller.scale;
      expect(initialScale, 1);

      await tester.sendKeyEvent(LogicalKeyboardKey.equal);
      await tester.pumpAndSettle();
      expect(controller.scale, 1.5);
      expect(reader.isCurrentPageZoomed, isTrue);
      controller.position = const Offset(50, 30);

      if (key == null) {
        controller.reset();
      } else {
        await tester.sendKeyEvent(key);
      }
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(controller.scale, initialScale);
      expect(controller.position, Offset.zero);
      expect(reader.isCurrentPageZoomed, isFalse);

      final photo = tester.widget<PhotoView>(find.byType(PhotoView));
      photo.onScaleEnd!(
        tester.element(find.byType(PhotoView)),
        ScaleEndDetails(),
        controller.initial,
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      if (key == null) {
        for (final scale in [2.0, 1.0]) {
          final center = tester.getCenter(find.byType(PhotoView));
          await tester.tapAt(center);
          await tester.pump(const Duration(milliseconds: 50));
          await tester.tapAt(center);
          await tester.pumpAndSettle();
          expect(controller.scale, scale);
          expect(reader.isCurrentPageZoomed, scale > 1);
          expect(tester.takeException(), isNull);
        }
      }
      await tester.pumpWidget(const SizedBox());
    });
  }
}
