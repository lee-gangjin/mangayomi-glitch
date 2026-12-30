import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/glitch/modules/anime/utils/up_next_prefetch_glitch.dart';
import 'package:mangayomi/glitch/services/video_inputs_glitch.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/video.dart';
import 'package:mangayomi/services/get_video_list.dart';
import 'package:mangayomi/services/http/hls_proxy.dart';

void main() {
  testWidgets(
    'prefetch starts the next episode once and retries after errors',
    (tester) async {
      final episode = Chapter(id: 7, mangaId: 1, name: 'ep');
      var calls = 0;
      var fail = true;
      final prefetch = UpNextPrefetchGlitch();
      final container = ProviderContainer(
        overrides: [
          getVideoListProvider(episode: episode).overrideWith((ref) async {
            calls++;
            if (fail) throw StateError('offline');
            return (<Video>[], false, <String>[], null);
          }),
        ],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: Consumer(
            builder: (context, ref, _) {
              prefetch.prefetch(ref, () => episode);
              prefetch.prefetch(ref, () => episode);
              return const SizedBox();
            },
          ),
        ),
      );
      await tester.pump();
      expect(calls, 1);
      fail = false;
      await tester.pump();
      final value = await container.read(
        getVideoListProvider(episode: episode).future,
      );
      expect(value.$1, isEmpty);
      expect(calls, 2);
      prefetch.close();
    },
  );

  testWidgets(
    'a prefetched episode that is not opened gives its sessions back',
    (tester) async {
      const entry = 'http://media.example/index.m3u8';
      const body = '#EXTM3U\n#EXTINF:2,\nsegment.ts\n#EXT-X-ENDLIST\n';
      final proxy = HlsProxyService.instance;
      Future<String> register() async => (await tester.runAsync(
        () => proxy.createPlaylistUrlGlitch(entry, [
          {'url': entry, 'body': body},
        ], {}),
      ))!;
      for (final (taken, late) in [
        (false, false),
        (false, true),
        (true, false),
      ]) {
        final episode = Chapter(id: 7, mangaId: 1, name: 'ep');
        final url = await register();
        final ready = Completer<void>();
        final prefetch = UpNextPrefetchGlitch();
        final container = ProviderContainer(
          overrides: [
            getVideoListProvider(episode: episode).overrideWith((ref) async {
              await ready.future;
              final videos = [Video(url, 'q', url)];
              retainVideoInputsGlitch(ref, videos);
              return (videos, false, <String>[], null);
            }),
          ],
        );
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: Consumer(
              builder: (context, ref, _) {
                prefetch.prefetch(ref, () => episode);
                return const SizedBox();
              },
            ),
          ),
        );
        if (!late) ready.complete();
        await tester.pump();
        final player = taken
            ? container.listen(
                getVideoListProvider(episode: episode),
                (_, _) {},
              )
            : null;
        prefetch.close();
        if (late) ready.complete();
        await tester.pump();
        await tester.pump();
        expect(await proxy.releasePlaylistUrlGlitch(url), taken);
        player?.close();
        await tester.pumpWidget(const SizedBox());
        container.dispose();
      }
    },
  );
}
