import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart';
import 'package:mangayomi/models/video.dart';
import 'package:mangayomi/utils/extensions/string_extensions.dart';

typedef DownloadVideoGlitch = ({Video video, bool hls});

Future<DownloadVideoGlitch?> selectDownloadVideoGlitch(
  List<Video> videos,
  Client client,
) async {
  final candidates = <DownloadVideoGlitch>[];
  final unknown = <Video>[];
  for (final video in videos) {
    final uri = Uri.tryParse(video.url);
    if (uri == null || !['http', 'https'].contains(uri.scheme)) continue;
    final type = _urlType(video.url) ?? _urlType(video.originalUrl);
    if (type == null) {
      unknown.add(video);
    } else {
      candidates.add((video: video, hls: type));
    }
  }
  for (final candidate in candidates) {
    if (!candidate.hls) return candidate;
  }
  if (candidates.isNotEmpty) return candidates.first;
  for (final video in unknown) {
    try {
      final type = await _probe(video, client);
      if (type != null) return (video: video, hls: type);
      // ignore: empty_catches
    } on Exception {}
  }
  return null;
}

bool? _urlType(String url) {
  final path = Uri.tryParse(url)?.path.toLowerCase() ?? '';
  if (path.endsWith('.m3u8') || path.endsWith('.m3u')) return true;
  if (url.isMediaVideo()) return false;
  return null;
}

Future<bool?> _probe(Video video, Client client) async {
  final request = Request('GET', Uri.parse(video.url))
    ..headers.addAll({...?video.headers, 'Range': 'bytes=0-2047'});
  final response = await client
      .send(request)
      .timeout(const Duration(seconds: 10));
  final stream = StreamIterator(
    response.stream.timeout(const Duration(seconds: 10)),
  );
  var subscribed = false;
  try {
    if (response.statusCode != 200 && response.statusCode != 206) return null;
    final mime =
        response.headers['content-type']
            ?.split(';')
            .first
            .trim()
            .toLowerCase() ??
        '';
    if (mime.contains('mpegurl')) return true;
    if (mime.startsWith('video/')) return false;
    final prefix = <int>[];
    subscribed = true;
    while (prefix.length < 32 && await stream.moveNext()) {
      prefix.addAll(stream.current.take(32 - prefix.length));
    }
    final text = utf8.decode(prefix, allowMalformed: true).trimLeft();
    if (text.startsWith('#EXTM3U')) return true;
    if (prefix.length >= 8 &&
        ascii.decode(prefix.sublist(4, 8), allowInvalid: true) == 'ftyp') {
      return false;
    }
    if (prefix.length >= 4 &&
        prefix[0] == 0x1a &&
        prefix[1] == 0x45 &&
        prefix[2] == 0xdf &&
        prefix[3] == 0xa3) {
      return false;
    }
    return null;
  } finally {
    await stream.cancel();
    if (!subscribed) await response.stream.listen(null).cancel();
  }
}
