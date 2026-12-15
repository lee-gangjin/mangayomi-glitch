import 'package:mangayomi/glitch/services/upscale/remote_upscale_server_limit_glitch.dart';

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/services/reader/u_chap_data_preload.dart';
import 'package:mangayomi/glitch/services/upscale/upscale_engine_glitch.dart';
import 'package:mangayomi/glitch/modules/manga/reader/upscale_glitch.dart';
import 'package:mangayomi/glitch/modules/manga/reader/upscale_status_glitch.dart';
import 'package:mangayomi/glitch/modules/manga/reader/upscale_prefetch_glitch.dart';

import '../../../services/upscale/fake_assistant_token_glitch.dart';

int _copy((String, String, int, int, String) request) {
  File(request.$1).copySync(request.$2);
  return 1;
}

class _Prefetch extends UpscalePrefetchGlitch {
  final submitted = <String>[];
  @override
  Future<void> add(String path, int mode) async => submitted.add(path);
}

void main() {
  fakeAssistantTokenGlitch();
  const mode = MangaUpscaleModeGlitch.anime4k;
  List<UChapDataPreload> pages() => List.generate(
    6,
    (i) => UChapDataPreload(null, null, null, false, null, i, null, i),
  );

  test('ahead pages wait for the current page before submission', () {
    final queue = _Prefetch();
    addTearDown(queue.reset);
    queue.prepareQueue(pages(), 0, mode);
    for (final index in [3, 1, 2]) {
      queue.maybeAdd(
        index: index,
        startIdx: 0,
        path: '/page-$index',
        mode: mode,
      );
    }
    expect(queue.submitted, isEmpty);
    queue.maybeAdd(index: 0, startIdx: 0, path: '/current', mode: mode);
    expect(queue.submitted, ['/current', '/page-1', '/page-2', '/page-3']);
  });

  test('later network results wait for earlier image numbers', () {
    final queue = _Prefetch();
    addTearDown(queue.reset);
    queue.prepareQueue(pages(), 0, mode);
    queue.maybeAdd(index: 0, startIdx: 0, path: null, mode: mode);
    for (final index in [3, 2]) {
      queue.maybeAdd(
        index: index,
        startIdx: 0,
        path: '/page-$index',
        mode: mode,
      );
    }
    expect(queue.submitted, isEmpty);
    queue.maybeAdd(index: 1, startIdx: 0, path: '/page-1', mode: mode);
    expect(queue.submitted, ['/page-1', '/page-2', '/page-3']);
  });

  test(
    'a page upscaled earlier is green as soon as the queue is built',
    () async {
      final directory = Directory.systemTemp.createTempSync('queue-ready');
      addTearDown(() => directory.deleteSync(recursive: true));
      final engine = UpscaleEngineGlitch(
        modelDirectory: (_) async => "test-models",
        serverLimit: RemoteUpscaleServerLimitGlitch(fetch: (_, _) async => 10),
        directory: () async => directory,
        process: _copy,
        cancelNative: () => 1,
        pauseNative: (_) {},
      );
      final source = File('${directory.path}/page-2.png')
        ..writeAsBytesSync([2]);
      expect(
        await engine.run(UpscaleJobGlitch(), source.path, mode.nativeMode),
        isNotNull,
      );
      expect(engine.isReadySync(source.path, mode.nativeMode), isTrue);
      final queue = UpscalePrefetchGlitch(engine: engine);
      addTearDown(queue.reset);
      final list = pages()..[2].resolvedFilePath = source.path;
      queue.prepareQueue(list, 0, mode);
      queue.maybeAdd(index: 0, startIdx: 0, path: null, mode: mode);
      await pumpEventQueue();
      expect(upscaleQueueStatusGlitch.value, [
        UpscaleStageGlitch.waiting,
        UpscaleStageGlitch.ready,
        UpscaleStageGlitch.waiting,
      ]);
    },
  );

  test('a page without a file yet stays waiting, not failed', () async {
    final queue = _Prefetch();
    addTearDown(queue.reset);
    queue.prepareQueue(pages(), 0, mode);
    queue.maybeAdd(index: 0, startIdx: 0, path: null, mode: mode);
    queue.maybeAdd(index: 1, startIdx: 0, path: null, mode: mode);
    queue.maybeAdd(index: 2, startIdx: 0, path: '/page-2', mode: mode);
    await pumpEventQueue();
    expect(upscaleQueueStatusGlitch.value.first, UpscaleStageGlitch.waiting);
    expect(queue.submitted, ['/page-2']);
  });

  test('failed image unblocks the next image without reordering it', () {
    final queue = _Prefetch();
    addTearDown(queue.reset);
    queue.prepareQueue(pages(), 0, mode);
    queue.maybeAdd(index: 0, startIdx: 0, path: null, mode: mode);
    queue.maybeAdd(index: 3, startIdx: 0, path: '/page-3', mode: mode);
    queue.failed(1);
    expect(queue.submitted, isEmpty);
    queue.maybeAdd(index: 2, startIdx: 0, path: '/page-2', mode: mode);
    expect(queue.submitted, ['/page-2', '/page-3']);
  });

  test('reset and shifted page identities reject late network results', () {
    final queue = _Prefetch();
    addTearDown(queue.reset);
    final old = pages();
    queue.prepareQueue(old, 0, mode);
    queue.maybeAdd(index: 0, startIdx: 0, path: null, mode: mode);
    queue.maybeAdd(index: 3, startIdx: 0, path: '/old-3', mode: mode);
    queue.prepareQueue(old.skip(1).toList(), 0, mode);
    queue.maybeAdd(index: 0, startIdx: 0, path: null, mode: mode);
    queue.maybeAdd(
      index: 1,
      startIdx: 0,
      pageKey: old[1].widgetKey(1),
      path: '/stale',
      mode: mode,
    );
    queue.failed(1, pageKey: old[1].widgetKey(1));
    queue.maybeAdd(
      index: 2,
      startIdx: 0,
      pageKey: old[3].widgetKey(2),
      path: '/new-3',
      mode: mode,
    );
    expect(queue.submitted, isEmpty);
    queue.maybeAdd(
      index: 1,
      startIdx: 0,
      pageKey: old[2].widgetKey(1),
      path: '/new-2',
      mode: mode,
    );
    expect(queue.submitted, ['/new-2', '/new-3']);
    queue.reset();
    queue.maybeAdd(index: 1, startIdx: 0, path: '/late', mode: mode);
    expect(queue.submitted, ['/new-2', '/new-3']);
  });
  test(
    'split halves count as one original image and skip the current original',
    () {
      final queue = _Prefetch();
      addTearDown(queue.reset);
      final list = pages();
      for (var i = 0; i < list.length; i++) {
        list[i].index = [0, 0, 1, 1, 2, 3][i];
      }
      queue.prepareQueue(list, 0, mode);
      queue.maybeAdd(index: 0, startIdx: 0, path: null, mode: mode);
      expect(queue.aheadFor(1, mode), 5);
      for (final index in [5, 4, 3, 2, 1]) {
        queue.maybeAdd(
          index: index,
          startIdx: 0,
          path: '/original-${list[index].index}',
          mode: mode,
        );
      }
      expect(queue.submitted, ['/original-1', '/original-2', '/original-3']);
    },
  );
}
