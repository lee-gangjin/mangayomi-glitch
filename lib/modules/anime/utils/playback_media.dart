import 'package:mangayomi/services/http/hls_proxy.dart'; // GLITCH
import 'package:mangayomi/models/video.dart' show Track, Video; // GLITCH
import 'package:flutter_riverpod/flutter_riverpod.dart'; // GLITCH
import 'package:mangayomi/models/chapter.dart'; // GLITCH
import 'package:mangayomi/services/get_video_list.dart'; // GLITCH
import 'dart:io';

import 'package:media_kit/media_kit.dart' hide Track;

/// Creates media without allowing media_kit's URI parser to reinterpret a
/// local file path.
///
/// In particular, a Windows UNC path such as `\\server\share` must retain
/// its host component so libmpv can open it.
Media playbackMedia(
  String resource, {
  required bool isLocal,
  Map<String, String>? httpHeaders,
  Duration? start,
  bool? windows,
}) {
  if (!isLocal) {
    return Media(resource, httpHeaders: httpHeaders, start: start);
  }

  return _LocalFileMedia(
    resource,
    httpHeaders: httpHeaders,
    start: start,
    windows: windows ?? Platform.isWindows,
  );
}

String localFileUri(String resource, {required bool windows}) {
  final uri = Uri.tryParse(resource);
  if (uri != null && uri.isScheme('file')) {
    return uri.toString();
  }
  return Uri.file(resource, windows: windows).toString();
}

// Media's constructors are not extendable, so implement its interface instead.
class _LocalFileMedia implements Media {
  _LocalFileMedia(
    String resource, {
    this.httpHeaders,
    this.start,
    this.end,
    this.extras,
    required bool windows,
  }) : uri = localFileUri(resource, windows: windows);

  @override
  final String uri;

  @override
  final Map<String, dynamic>? extras;

  @override
  final Map<String, String>? httpHeaders;

  @override
  final Duration? start;

  @override
  final Duration? end;

  @override
  Media copyWith({
    String? uri,
    Map<String, dynamic>? extras,
    Map<String, String>? httpHeaders,
    Duration? start,
    Duration? end,
  }) {
    return _LocalFileMedia(
      uri ?? this.uri,
      extras: extras ?? this.extras,
      httpHeaders: httpHeaders ?? this.httpHeaders,
      start: start ?? this.start,
      end: end ?? this.end,
      windows: false,
    );
  }

  @override
  bool operator ==(Object other) => other is Media && other.uri == uri;

  @override
  int get hashCode => uri.hashCode;

  @override
  String toString() =>
      'Media($uri, extras: $extras, httpHeaders: $httpHeaders, start: $start, end: $end)';
}

// GLITCH
class UpNextPrefetchGlitch {
  ProviderSubscription<AsyncValue<Object?>>? _sub;

  void prefetch(WidgetRef ref, Chapter Function() episode) {
    if (_sub != null) return;
    final provider = getVideoListProvider(episode: episode());
    _sub ??= ref.listenManual(provider, (_, next) {
      if (!next.hasError) return;
      close();
      ref.invalidate(provider);
    });
  }

  void close() {
    _sub?.close();
    _sub = null;
  }
}

// GLITCH
void stopPlaybackPrefetchGlitch(Object owner) =>
    HlsProxyService.instance.stopPrefetchGlitch(owner);

void claimPlaybackInputsGlitch(List<Video> videos, Object owner) =>
    HlsProxyService.instance.claimPlaybackGlitch(
      videoInputsGlitch(videos),
      owner,
    );

final _playlist = RegExp(r'\.m3u8?$', caseSensitive: false);

Future<String> playbackUrlGlitch(
  String url,
  Map<String, String>? headers, {
  required bool isLocal,
  Duration start = Duration.zero,
  bool mihon = false,
  Object? owner,
  List<Track>? audios,
}) async {
  final uri = Uri.tryParse(url);
  if (mihon && !isLocal) {
    if (uri == null ||
        !['http', 'https'].contains(uri.scheme) ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty) {
      throw const FormatException('Mihon playback address');
    }
    return url;
  }
  if (!isLocal && uri != null) {
    if (uri.host == '127.0.0.1') url = (await HlsProxyService.instance.resolveHlsGlitch(uri)).toString(); // GLITCH
    HlsProxyService.instance.setPlaybackStartGlitch(uri, start);
    if (owner != null) {
      HlsProxyService.instance.claimPlaybackGlitch([
        url,
        ...?audios?.map((track) => track.file),
      ], owner);
    }
  }
  if (isLocal ||
      uri == null ||
      !['http', 'https'].contains(uri.scheme) ||
      ['localhost', '127.0.0.1', '::1'].contains(uri.host) ||
      !_playlist.hasMatch(uri.path)) {
    return url;
  }
  final proxied = await HlsProxyService.instance.createUrl(
    url,
    headers ?? {},
    start: start,
  );
  if (owner != null) {
    HlsProxyService.instance.claimPlaybackGlitch([proxied], owner);
  }
  return proxied;
}
