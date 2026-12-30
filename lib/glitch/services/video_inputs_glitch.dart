import 'package:mangayomi/models/video.dart';
import 'package:mangayomi/services/http/hls_proxy.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

export 'download_manager/offline_subtitles_glitch.dart'
    show offlineSubtitlesGlitch;

Iterable<String?> videoInputsGlitch(List<Video> videos) sync* {
  for (final video in videos) {
    yield video.url;
    for (final track in video.audios ?? const <Track>[]) {
      yield track.file;
    }
  }
}

void retainVideoInputsGlitch(Ref ref, List<Video> videos) {
  final proxy = HlsProxyService.instance;
  proxy.claimPlaybackGlitch(videoInputsGlitch(videos), ref, inputsOnly: true);
  if (ref.mounted) {
    void refresh() {
      for (final video in videos) {
        video.url = proxy.currentPlaylistGlitch(video.url);
        for (final track in video.audios ?? const <Track>[]) {
          if (track.file case final url?) {
            track.file = proxy.currentPlaylistGlitch(url);
          }
        }
      }
    }

    if (videoInputsGlitch(videos).nonNulls.any(proxy.ownsPlaylistGlitch)) {
      refresh();
      final sub = proxy.reboundGlitch.listen((_) => refresh());
      ref.onDispose(sub.cancel);
    }
    ref.onDispose(() => proxy.stopPrefetchGlitch(ref));
  } else {
    proxy.stopPrefetchGlitch(ref);
  }
}
