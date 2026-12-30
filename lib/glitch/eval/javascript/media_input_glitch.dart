import 'package:flutter_qjs/flutter_qjs.dart';
import 'package:mangayomi/services/http/hls_proxy.dart';

void registerMediaInputGlitch(JavascriptRuntime runtime) {
  runtime.onMessage(
    'releaseHlsPlaylistUrl',
    (dynamic args) =>
        HlsProxyService.instance.releasePlaylistUrlGlitch(args[0] as String),
  );
  runtime.onMessage('createHlsPlaylistUrl', (dynamic args) async {
    try {
      return await HlsProxyService.instance.createPlaylistUrlGlitch(
        args[0] as String,
        args[1] as List,
        args.length > 2 ? args[2] as Map : const {},
      );
    } on FormatException {
      rethrow;
    } catch (_) {
      throw const FormatException('Unable to register HLS playlists');
    }
  });
  runtime.evaluate('''
const supportsHlsAudioDownload = true;
async function createHlsPlaylistUrl(url, playlists, headersByOrigin = {}) {
  return await sendMessage("createHlsPlaylistUrl", JSON.stringify([url, playlists, headersByOrigin]));
}
async function releaseHlsPlaylistUrl(url) {
  return await sendMessage("releaseHlsPlaylistUrl", JSON.stringify([url]));
}
''');
}
