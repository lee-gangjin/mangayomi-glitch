import 'package:mangayomi/services/http/hls_proxy.dart';

const playbackNetworkOptionsGlitch = {
  'network-timeout': '35',
  'tls-verify': 'no',
};

void stopPlaybackPrefetchGlitch() =>
    HlsProxyService.instance.stopPrefetchGlitch();

Future<String> playbackUrlGlitch(
  String url,
  Map<String, String>? headers, {
  required bool isLocal,
  Duration start = Duration.zero,
}) async {
  final uri = Uri.tryParse(url);
  if (!isLocal && uri != null) {
    HlsProxyService.instance.setPlaybackStartGlitch(uri, start);
  }
  if (isLocal ||
      uri == null ||
      !['http', 'https'].contains(uri.scheme) ||
      ['localhost', '127.0.0.1', '::1'].contains(uri.host) ||
      !RegExp(r'\.m3u8?$', caseSensitive: false).hasMatch(uri.path)) {
    return url;
  }
  return HlsProxyService.instance.createUrl(url, headers ?? {}, start: start);
}
