import 'dart:io';

import 'package:mangayomi/glitch/eval/mihon/runtime_glitch.dart';
import 'package:mangayomi/glitch/services/video_inputs_glitch.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/models/video.dart';
import 'package:mangayomi/repositories/source_repository.dart';
import 'package:mangayomi/services/http/hls_proxy.dart';
import 'package:mangayomi/utils/error_toast.dart';

File? mihonPlaybackRootsGlitch(int? sourceId, {required bool isLocal}) {
  if (isLocal ||
      sourceId == null ||
      sourceRepository.getById(sourceId)?.sourceCodeLanguage !=
          SourceCodeLanguage.mihon) {
    return null;
  }
  final pem = mihonRootCertificatesGlitch();
  final dir = Directory.systemTemp.createTempSync('mihon-roots-');
  return File.fromUri(dir.uri.resolve('roots.pem'))..writeAsStringSync(pem);
}

Map<String, String> playbackNetworkOptionsGlitch(File? roots) => {
  'tls-verify': roots == null ? 'no' : 'yes',
  if (roots != null) 'tls-ca-file': roots.path,
};

void recordPlaybackErrorGlitch(String error) {
  if (!error.startsWith('Failed to open http') &&
      !error.startsWith('Failed to recognize file format')) {
    return;
  }
  recordError(
    SocketException(withoutAddressGlitch(error)),
    source: 'anime playback',
  );
}

String withoutAddressGlitch(String text) => text.trim().replaceFirstMapped(
  RegExp(r'(https?://)(?:[^\s/?#]*@)?([^\s/?#]*).*', dotAll: true),
  (match) => '${match[1]}${match[2]}',
);

void stopPlaybackPrefetchGlitch(Object owner) =>
    HlsProxyService.instance.stopPrefetchGlitch(owner);

void claimPlaybackInputsGlitch(List<Video> videos, Object owner) =>
    HlsProxyService.instance.claimPlaybackGlitch(
      videoInputsGlitch(videos),
      owner,
    );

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
      !RegExp(r'\.m3u8?$', caseSensitive: false).hasMatch(uri.path)) {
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
