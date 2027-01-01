import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/modules/anime/utils/subtitle_sync_glitch.dart';
import 'package:media_kit/media_kit.dart';

void main() {
  test(
    'initial and stale native events cannot replace source subtitles',
    () async {
      final sync = SubtitleSyncGlitch();
      var initialized = false;
      var reads = 0;
      Future<SubtitleTrack> nativeNone() async {
        reads++;
        return SubtitleTrack.no();
      }

      expect(await sync.read(nativeNone, ready: () => initialized), isNull);
      expect(reads, 0);

      initialized = true;
      final stale = Completer<SubtitleTrack>();
      final oldRead = sync.read(() => stale.future, ready: () => initialized);
      final applied = Completer<void>();
      final selecting = sync.select(() => applied.future);
      expect(await sync.read(nativeNone, ready: () => initialized), isNull);
      applied.complete();
      await selecting;
      stale.complete(SubtitleTrack.no());
      expect(await oldRead, isNull);

      final source = SubtitleTrack.uri('https://example.org/site.vtt');
      expect(
        await sync.read(() async => source, ready: () => initialized),
        source,
      );

      final oldMedia = Completer<SubtitleTrack>();
      final oldMediaRead = sync.read(() => oldMedia.future, ready: () => true);
      sync.invalidate();
      oldMedia.complete(SubtitleTrack.no());
      expect(await oldMediaRead, isNull);

      await expectLater(
        sync.select(() async => throw StateError('load failed')),
        throwsStateError,
      );
      expect(
        await sync.read(nativeNone, ready: () => true),
        SubtitleTrack.no(),
      );
    },
  );
}
