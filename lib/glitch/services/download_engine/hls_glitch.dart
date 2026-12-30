import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:mangayomi/glitch/services/download_manager/downloaded_video_glitch.dart';
import 'package:crypto/crypto.dart';
import 'package:encrypt/encrypt.dart' as encrypt;
import 'package:mangayomi/glitch/services/http/hls_key_glitch.dart';
import 'package:mangayomi/glitch/services/wireguard/exit_route_glitch.dart';
import 'package:path/path.dart' as p;

import 'package:mangayomi/glitch/services/download_manager/download_receipt_glitch.dart';
import 'package:mangayomi/models/page.dart';

import 'fetch_glitch.dart';
import 'hls_mux_glitch.dart';

import 'package:mangayomi/glitch/models/download_job_glitch.dart';

typedef HlsSegmentGlitch = ({
  String url,
  String? keyUrl,
  Uint8List? iv,
  int sequence,
});

typedef HlsRenditionGlitch = ({
  String url,
  String language,
  String name,
  bool preferred,
});

class HlsPlaylistGlitch {
  const HlsPlaylistGlitch(
    this.url,
    this.segments, [
    this.audio = const [],
    this.resolution,
  ]);
  final List<HlsRenditionGlitch> audio;
  final String? resolution;
  final String url;
  final List<HlsSegmentGlitch> segments;
}

HlsPlaylistGlitch parseHlsGlitch(String url, String body) {
  final segments = <HlsSegmentGlitch>[];
  String? keyUrl;
  Uint8List? iv;
  var encrypted = false;
  var sequence = 0;
  for (final raw in const LineSplitter().convert(body)) {
    final line = raw.trim();
    if (line.isEmpty) continue;
    if (line.startsWith('#EXT-X-MEDIA-SEQUENCE:')) {
      sequence = int.tryParse(line.substring(22).trim()) ?? 0;
    } else if (line.startsWith('#EXT-X-BYTERANGE')) {
      throw const DownloadFatalGlitch(
        'Byte-range HLS playlists are unsupported',
      );
    } else if (line.startsWith('#EXT-X-KEY:')) {
      final attributes = _attributes(line.substring(11));
      final method = attributes['METHOD']?.toUpperCase();
      if (method == null || method == 'NONE') {
        encrypted = false;
        keyUrl = null;
        iv = null;
      } else if (method == 'AES-128') {
        encrypted = true;
        final reference = attributes['URI'];
        keyUrl = reference == null
            ? null
            : resolveHlsReferenceGlitch(url, reference);
        iv = _hex(attributes['IV']);
      } else {
        throw const DownloadFatalGlitch('Unsupported HLS encryption');
      }
    } else if (line.startsWith('#EXT-X-MAP:')) {
      final reference = _attributes(line.substring(11))['URI'];
      if (reference != null) {
        segments.add((
          url: resolveHlsReferenceGlitch(url, reference),
          keyUrl: null,
          iv: null,
          sequence: -1,
        ));
      }
    } else if (!line.startsWith('#')) {
      segments.add((
        url: resolveHlsReferenceGlitch(url, line),
        keyUrl: encrypted ? keyUrl ?? '' : null,
        iv: iv,
        sequence: sequence++,
      ));
    }
  }
  return HlsPlaylistGlitch(url, segments);
}

Map<String, String> _attributes(String text) => {
  for (final match in RegExp(r'([A-Z0-9-]+)=("[^"]*"|[^,]*)').allMatches(text))
    match[1]!: match[2]!.startsWith('"')
        ? match[2]!.substring(1, match[2]!.length - 1)
        : match[2]!,
};

Uint8List? _hex(String? value) {
  if (value == null) return null;
  if (!RegExp(r'^(?:0[xX])?[a-fA-F0-9]{1,32}$').hasMatch(value)) {
    throw const DownloadFatalGlitch('Invalid HLS IV');
  }
  final digits = value.toLowerCase().replaceFirst('0x', '').padLeft(32, '0');
  return Uint8List.fromList([
    for (var i = 0; i < 32; i += 2)
      int.parse(digits.substring(i, i + 2), radix: 16),
  ]);
}

Future<HlsPlaylistGlitch> loadHlsGlitch(
  DownloadFetchGlitch fetch,
  String url,
  Map<String, String>? headers, {
  bool audioOnly = false,
}) async {
  var current = url;
  final audio = <HlsRenditionGlitch>[];
  String? resolution;
  for (var depth = 0; depth < 5; depth++) {
    final body = utf8.decode(
      await fetch.bytes(current, headers),
      allowMalformed: true,
    );
    final variant = _variant(current, body);
    if (variant == null) {
      if ((audioOnly || audio.isNotEmpty) &&
          (!body.trimLeft().startsWith('#EXTM3U') ||
              body.contains('#EXT-X-MAP:') ||
              body.contains('#EXT-X-DISCONTINUITY'))) {
        throw const DownloadFatalGlitch('Unsupported HLS media playlist');
      }
      final media = parseHlsGlitch(current, body);
      return HlsPlaylistGlitch(current, media.segments, audio, resolution);
    }
    if (audioOnly) {
      throw const DownloadFatalGlitch('Expected an HLS audio media playlist');
    }
    resolution = variant.attributes['RESOLUTION'] ?? resolution;
    if (variant.attributes['AUDIO'] case final group?) {
      final matches = [
        for (final line in const LineSplitter().convert(body))
          if (line.trim().startsWith('#EXT-X-MEDIA:')) _attributes(line),
      ].where((m) => m['TYPE'] == 'AUDIO' && m['GROUP-ID'] == group).toList();
      if (matches.isEmpty || audio.isNotEmpty || matches.length > 16) {
        throw const DownloadFatalGlitch('Invalid HLS audio group');
      }
      if (matches.any((m) => m.containsKey('URI'))) {
        for (final m in matches) {
          final uri = m['URI']?.trim();
          if (uri == null || uri.isEmpty) {
            throw const DownloadFatalGlitch('Missing HLS audio playlist');
          }
          audio.add((
            url: resolveHlsReferenceGlitch(current, uri),
            language: m['LANGUAGE'] ?? 'und',
            name: m['NAME'] ?? '',
            preferred: m['DEFAULT'] == 'YES',
          ));
        }
      }
    }
    current = variant.url;
  }
  throw const DownloadFatalGlitch('Too many nested HLS playlists');
}

typedef _Part = ({
  String url,
  Uint8List? key,
  Uint8List? iv,
  Map<String, String>? headers,
});

typedef HlsPlanGlitch = ({
  List<_Part> segments,
  List<HlsMuxTrackGlitch> tracks,
  (int, int)? size,
  String fingerprint,
});

String _resource(String url) {
  final uri = Uri.parse(url);
  const signatures = {
    'sig',
    'signature',
    'token',
    'expires',
    'exp',
    't',
    'policy',
    'key-pair-id',
    'x-amz-signature',
    'x-amz-date',
    'x-amz-expires',
    'x-amz-security-token',
  };
  if (!uri.hasQuery) return url;
  final query = uri.query
      .split('&')
      .where(
        (part) => !signatures.contains(part.split('=').first.toLowerCase()),
      )
      .join('&');
  return uri.replace(query: query).toString().replaceFirst(RegExp(r'\?$'), '');
}

Future<HlsPlanGlitch> prepareHlsGlitch(
  DownloadFetchGlitch fetch,
  String url,
  Map<String, String>? headers,
  HlsKeyGlitch overrides,
) async {
  final playlist = await loadHlsGlitch(fetch, url, headers);
  (int, int)? size;
  if (playlist.audio.isNotEmpty) {
    final dimensions = playlist.resolution
        ?.split('x')
        .map(int.tryParse)
        .toList();
    if (dimensions == null ||
        dimensions.length != 2 ||
        dimensions.any((v) => v == null || v <= 0 || v > 65535)) {
      throw const DownloadFatalGlitch('Missing or invalid HLS resolution');
    }
    size = (dimensions.first!, dimensions.last!);
  }
  final segments = <_Part>[];
  final tracks = <HlsMuxTrackGlitch>[];
  final origin = Uri.parse(url);
  late final routed = ExitRouteGlitch.stamp(null, ExitRouteGlitch.of(headers));
  Map<String, String>? scoped(String address) {
    if (tracks.isEmpty) return headers;
    final uri = Uri.parse(address);
    if (uri.userInfo.isNotEmpty ||
        uri.host.isEmpty ||
        !['http', 'https'].contains(uri.scheme) ||
        (origin.scheme == 'https' && uri.scheme != 'https')) {
      throw const DownloadFatalGlitch('Invalid HLS audio address');
    }
    return uri.origin == origin.origin ? headers : routed;
  }

  final identity = <Object>[_resource(url)];
  Future<void> add(HlsPlaylistGlitch media) async {
    if (media.segments.isEmpty) {
      throw const DownloadRetryGlitch(
        'The playlist has no segments',
        refresh: true,
      );
    }
    final local = <String, Uint8List>{};
    identity.add(_resource(media.url));
    for (final segment in media.segments) {
      final address = segment.keyUrl;
      Uint8List? key;
      if (address != null) {
        final supplied = tracks.isEmpty || address.isEmpty
            ? overrides.of(address)
            : overrides.keys[address];
        key = local[address] ??=
            supplied ?? await fetch.bytes(address, scoped(address));
        if (key.length != 16) {
          throw const DownloadRetryGlitch('Invalid HLS key', refresh: true);
        }
      }
      segments.add((
        url: segment.url,
        key: key,
        iv: key == null ? null : hlsSegmentIvGlitch(segment),
        headers: scoped(segment.url),
      ));
      identity.add([
        _resource(segment.url),
        segment.sequence,
        if (address != null) ...[_resource(address), key, segment.iv],
      ]);
    }
  }

  await add(playlist);
  for (final audio in playlist.audio) {
    tracks.add((
      first: segments.length,
      language: audio.language,
      name: audio.name,
      preferred: audio.preferred,
    ));
    await add(
      await loadHlsGlitch(fetch, audio.url, scoped(audio.url), audioOnly: true),
    );
  }
  return (
    segments: segments,
    tracks: tracks,
    size: size,
    fingerprint: sha256.convert(utf8.encode(jsonEncode(identity))).toString(),
  );
}

Future<void> bindHlsSegmentsGlitch(Directory temp, String fingerprint) async {
  final marker = File(p.join(temp.path, 'playlist-glitch.sha256'));
  if (temp.existsSync()) {
    if (marker.existsSync() && await marker.readAsString() == fingerprint) {
      return;
    }
    final segment = RegExp(r'^TS_\d+\.ts(\..*)?$');
    await for (final file in temp.list(followLinks: false)) {
      if (file is File && segment.hasMatch(p.basename(file.path))) {
        await file.delete();
      }
    }
  } else {
    await temp.create(recursive: true);
  }
  await marker.writeAsString(fingerprint, flush: true);
}

Future<File> transferHlsGlitch({
  required DownloadFetchGlitch fetch,
  required String url,
  required Map<String, String>? headers,
  required File output,
  required Directory temp,
  required void Function(double fraction) onProgress,
  int workers = 4,
}) async {
  final overrides = HlsKeyGlitch(headers ?? const {});
  final plain = headers == null ? null : overrides.headers;
  Future<HlsPlanGlitch> load() =>
      prepareHlsGlitch(fetch, url, plain, overrides);
  final playlist = await load();
  final split = playlist.tracks.isNotEmpty;
  final target = split ? File(p.setExtension(output.path, '.mkv')) : output;
  final work = split ? await temp.parent.createTemp('.tmp_hls_audio_') : temp;
  if (!split) await bindHlsSegmentsGlitch(work, playlist.fingerprint);
  final staged = File(p.join(work.path, 'mux.part'));
  try {
    await _transfer(fetch, playlist, load, staged, work, onProgress, workers);
    if (fetch.cancelled()) throw const DownloadCancelledGlitch();
    publishVideoGlitch(staged, target);
  } catch (_) {
    if (split && work.existsSync()) await work.delete(recursive: true);
    if (!split && staged.existsSync()) staged.deleteSync();
    rethrow;
  }
  await work.delete(recursive: true);
  onProgress(1);
  return target;
}

Future<void> _transfer(
  DownloadFetchGlitch fetch,
  HlsPlanGlitch playlist,
  Future<HlsPlanGlitch> Function() load,
  File staged,
  Directory temp,
  void Function(double) onProgress,
  int workers,
) async {
  final total = playlist.segments.length;
  Future<HlsPlanGlitch>? reload;
  var done = 0;
  File segmentFile(int index) => hlsSegmentFileGlitch(temp, index);
  final queue = Queue<int>();
  for (var index = 0; index < total; index++) {
    final file = segmentFile(index);
    if (file.existsSync() && file.lengthSync() > 0) {
      done++;
    } else {
      queue.add(index);
    }
  }
  onProgress(done / (total + 1));

  Future<void> one(int index, HlsPlanGlitch plan) async {
    final segment = plan.segments[index];
    final file = segmentFile(index);
    final raw = File('${file.path}.raw');
    if (fetch.cancelled()) throw const DownloadCancelledGlitch();
    if (!raw.existsSync() ||
        !verifiedDownloadFile(PageUrl(segment.url, fileName: raw.path), raw)) {
      await fetch.file(segment.url, segment.headers, raw);
    }
    if (hlsMarkupGlitch(raw)) {
      raw.deleteSync();
      throw const DownloadRetryGlitch('A segment is a web page', refresh: true);
    }
    final key = segment.key;
    if (key == null) {
      await raw.rename(file.path);
      return;
    }
    if (plan.tracks.isNotEmpty &&
        raw.lengthSync() >
            hlsMuxSegmentLimitGlitch(video: index < plan.tracks.first.first) +
                16) {
      throw const DownloadFatalGlitch('Oversized encrypted HLS segment');
    }
    final iv = segment.iv!;
    final staged = '${file.path}.part';
    await _decryptApart(raw.path, staged, key, iv);
    await File(staged).rename(file.path);
    await raw.delete();
  }

  Future<void> worker() async {
    while (queue.isNotEmpty) {
      final index = queue.removeFirst();
      final current = reload == null ? playlist : await reload!;
      try {
        await one(index, current);
      } on DownloadRetryGlitch catch (error) {
        if (!error.refresh) rethrow;
        final fresh = await (reload ??= load().then((next) {
          if (next.fingerprint != playlist.fingerprint) {
            throw const DownloadRetryGlitch('Playlist changed', refresh: true);
          }
          return next;
        }));
        if (fresh.segments[index].url == current.segments[index].url) rethrow;
        await one(index, fresh);
      }
      done++;
      onProgress(done / (total + 1));
    }
  }

  final failures = <Object>[];
  await Future.wait([
    for (var i = 0; i < workers.clamp(1, 8); i++)
      worker().catchError((Object error) {
        failures.add(error);
        queue.clear();
      }),
  ]);
  if (failures.isNotEmpty) throw failures.first;
  if (fetch.cancelled()) throw const DownloadCancelledGlitch();
  if (playlist.tracks.isEmpty) {
    await _mergeApart(staged.path, temp.path, total);
  } else {
    final stop = File('${staged.path}.stop');
    final detach = fetch.onCancel(() => stop.createSync());
    try {
      await muxHlsGlitch(
        staged.path,
        [for (var i = 0; i < total; i++) segmentFile(i).path],
        playlist.tracks,
        playlist.size!,
      );
    } finally {
      detach();
    }
  }
}

Future<void> _decryptApart(
  String source,
  String target,
  Uint8List key,
  Uint8List iv,
) => Isolate.run(() => _decrypt(source, target, key, iv));

Future<void> _mergeApart(String output, String directory, int total) =>
    Isolate.run(() => mergeHlsSegmentsGlitch(output, directory, total));

File hlsSegmentFileGlitch(Directory temp, int index) =>
    File(p.join(temp.path, 'TS_${index + 1}.ts'));

Uint8List hlsSegmentIvGlitch(HlsSegmentGlitch segment) =>
    segment.iv ?? _sequenceIv(segment.sequence);

Uint8List _sequenceIv(int sequence) {
  final iv = Uint8List(16);
  ByteData.view(iv.buffer).setUint64(8, sequence);
  return iv;
}

void _decrypt(String source, String target, Uint8List key, Uint8List iv) {
  final cipher = encrypt.AES(encrypt.Key(key), mode: encrypt.AESMode.cbc);
  final plain = cipher.decrypt(
    encrypt.Encrypted(File(source).readAsBytesSync()),
    iv: encrypt.IV(iv),
  );
  File(target).writeAsBytesSync(plain, flush: true);
}

String resolveHlsReferenceGlitch(String playlistUrl, String reference) {
  final base = Uri.parse(playlistUrl);
  final value = reference.trim();
  if (value.isEmpty) return base.toString();

  final parsed = Uri.parse(value);
  if (parsed.hasScheme) return parsed.toString();
  if (parsed.host.isNotEmpty) return base.resolve(value).toString();

  if (base.pathSegments.isNotEmpty &&
      base.pathSegments.first == 'video' &&
      parsed.pathSegments.isNotEmpty &&
      parsed.pathSegments.first == 'video') {
    return base
        .replace(
          path: parsed.path.startsWith('/') ? parsed.path : '/${parsed.path}',
          query: parsed.hasQuery ? parsed.query : null,
          fragment: parsed.hasFragment ? parsed.fragment : null,
        )
        .toString();
  }
  return base.resolve(value).toString();
}

String? selectHlsVariantGlitch(String playlistUrl, String body) =>
    _variant(playlistUrl, body)?.url;

({String url, Map<String, String> attributes})? _variant(
  String playlistUrl,
  String body,
) {
  Map<String, String>? pending;
  ({String url, Map<String, String> attributes})? best;
  var bestBandwidth = -1;
  for (final raw in const LineSplitter().convert(body)) {
    final line = raw.trim();
    if (line.toUpperCase().startsWith('#EXT-X-STREAM-INF:')) {
      pending = _attributes(line);
    } else if (pending != null && line.isNotEmpty && !line.startsWith('#')) {
      final bandwidth = int.tryParse(pending['BANDWIDTH'] ?? '') ?? 0;
      if (bandwidth >= bestBandwidth) {
        best = (
          url: resolveHlsReferenceGlitch(playlistUrl, line),
          attributes: pending,
        );
        bestBandwidth = bandwidth;
      }
      pending = null;
    }
  }
  return best;
}

String hlsTempNameGlitch(String url) =>
    '.tmp_hls_${sha256.convert(utf8.encode(url)).toString().substring(0, 16)}';

Future<void> mergeHlsSegmentsGlitch(
  String output,
  String directory,
  int total,
) async {
  if (total <= 0) throw StateError('No segments to merge');
  final partial = File('$output.part');
  final sink = partial.openWrite();
  try {
    try {
      for (var index = 1; index <= total; index++) {
        final file = File(p.join(directory, 'TS_$index.ts'));
        if (!await file.exists() || await file.length() == 0) {
          throw StateError('Missing or empty segment $index');
        }
        await sink.addStream(file.openRead());
      }
      await sink.flush();
    } finally {
      await sink.close();
    }
    await partial.rename(output);
  } catch (_) {
    if (await partial.exists()) await partial.delete();
    rethrow;
  }
}
