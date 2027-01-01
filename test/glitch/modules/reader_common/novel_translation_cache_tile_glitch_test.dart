import 'dart:io';

import 'package:bot_toast/bot_toast.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/modules/reader_common/novel_translation_cache_tile_glitch.dart';
import 'package:mangayomi/providers/novel_translation_queue_glitch.dart';
import 'package:mangayomi/repositories/novel_translation_store_glitch.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

class _Queue extends NovelTranslationQueueGlitch {
  final calls = <int?>[];
  @override
  Future<List<NovelTranslationJobGlitch>> build() async => [];
  @override
  Future<void> clearCache({int? mangaId, int? chapterId}) async =>
      calls.add(mangaId);
}

class _Paths extends PathProviderPlatform {
  _Paths(this.path);
  final String path;
  @override
  Future<String?> getApplicationSupportPath() async => path;
}

void main() {
  late Directory directory;
  late PathProviderPlatform previous;
  setUp(() {
    directory = Directory.systemTemp.createTempSync('cache-tile');
    previous = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _Paths(directory.path);
    File('${directory.path}/glitch_translate/ocr-v1/a.json')
        .createSync(recursive: true);
  });
  tearDown(() {
    PathProviderPlatform.instance = previous;
    directory.deleteSync(recursive: true);
  });
  for (final mangaId in <int?>[null, 2]) {
    testWidgets(
      'cache reset confirms ${mangaId == null ? 'all series' : 'one series'} and supports cancel',
      (tester) async {
        final queue = _Queue();
        final container = ProviderContainer(
          overrides: [
            novelTranslationQueueProviderGlitch.overrideWith(() => queue),
          ],
        );
        addTearDown(container.dispose);
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              builder: BotToastInit(),
              home: Scaffold(
                body: NovelTranslationCacheTileGlitch(mangaId: mangaId),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Reset translation cache'));
        await tester.pumpAndSettle();
        expect(
          find.textContaining(
            mangaId == null
                ? 'Deletes recognized text and manga and novel translations'
                : 'Deletes cached novel translations for this series',
          ),
          findsOneWidget,
        );
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect(queue.calls, isEmpty);
        await tester.tap(find.text('Reset translation cache'));
        await tester.pumpAndSettle();
        await tester.runAsync(() async {
          await tester.tap(find.text('Reset'));
          for (var i = 0; i < 50; i++) {
            await tester.pump();
            if (queue.calls.isNotEmpty &&
                find.byType(CircularProgressIndicator).evaluate().isEmpty) {
              break;
            }
            await Future<void>.delayed(const Duration(milliseconds: 20));
          }
        });
        await tester.pumpAndSettle();
        expect(queue.calls, [mangaId]);
        expect(
          Directory('${directory.path}/glitch_translate/ocr-v1').existsSync(),
          mangaId != null,
        );
        await tester.pumpWidget(const SizedBox());
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );
  }
}
