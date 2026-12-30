import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/models/video.dart';
import 'package:mangayomi/services/http/hls_proxy.dart';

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
    ref.onDispose(() => proxy.stopPrefetchGlitch(ref));
  } else {
    proxy.stopPrefetchGlitch(ref);
  }
}
