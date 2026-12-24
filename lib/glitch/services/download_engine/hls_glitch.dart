import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:encrypt/encrypt.dart' as encrypt;
import 'package:mangayomi/glitch/services/http/hls_key_glitch.dart';
import 'package:path/path.dart' as p;

import 'package:mangayomi/glitch/services/download_manager/download_receipt_glitch.dart';
import 'package:mangayomi/models/page.dart';

import 'fetch_glitch.dart';

import 'package:mangayomi/glitch/models/download_job_glitch.dart';

typedef HlsSegmentGlitch = ({
  String url,
  String? keyUrl,
  Uint8List? iv,
  int sequence,
});

class HlsPlaylistGlitch {
  const HlsPlaylistGlitch(this.url, this.segments);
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
        throw DownloadFatalGlitch('Unsupported HLS encryption $method');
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
  final digits = value.toLowerCase().replaceFirst('0x', '').padLeft(32, '0');
  return Uint8List.fromList([
    for (var i = 0; i < 32; i += 2)
      int.parse(digits.substring(i, i + 2), radix: 16),
  ]);
}

Future<HlsPlaylistGlitch> loadHlsGlitch(
  DownloadFetchGlitch fetch,
  String url,
  Map<String, String>? headers,
) async {
  var current = url;
  for (var depth = 0; depth < 5; depth++) {
    final body = utf8.decode(
      await fetch.bytes(current, headers),
      allowMalformed: true,
    );
    final variant = selectHlsVariantGlitch(current, body);
    if (variant == null) return parseHlsGlitch(current, body);
    current = variant;
  }
  throw const DownloadFatalGlitch('Too many nested HLS playlists');
}

typedef HlsPlanGlitch = ({
  List<HlsSegmentGlitch> segments,
  Map<String, Uint8List> keys,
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
  if (playlist.segments.isEmpty) {
    throw const DownloadRetryGlitch(
      'The playlist has no segments',
      refresh: true,
    );
  }
  final keys = <String, Uint8List>{};
  for (final segment in playlist.segments) {
    final address = segment.keyUrl;
    if (address == null || keys.containsKey(address)) continue;
    final key = overrides.of(address) ?? await fetch.bytes(address, headers);
    if (key.length != 16) {
      throw const DownloadRetryGlitch('Invalid HLS key', refresh: true);
    }
    keys[address] = key;
  }
  final identity = [
    _resource(url),
    _resource(playlist.url),
    for (final segment in playlist.segments)
      [
        _resource(segment.url),
        segment.sequence,
        if (segment.keyUrl case final address?) ...[
          _resource(address),
          keys[address],
          segment.iv,
        ],
      ],
  ];
  return (
    segments: playlist.segments,
    keys: keys,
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

Future<void> transferHlsGlitch({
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
  final total = playlist.segments.length;
  await bindHlsSegmentsGlitch(temp, playlist.fingerprint);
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
      await fetch.file(segment.url, plain, raw);
    }
    if (hlsMarkupGlitch(raw)) {
      raw.deleteSync();
      throw const DownloadRetryGlitch('A segment is a web page', refresh: true);
    }
    final keyUrl = segment.keyUrl;
    if (keyUrl == null) {
      await raw.rename(file.path);
      return;
    }
    final key = plan.keys[keyUrl]!;
    final iv = hlsSegmentIvGlitch(segment);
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
  await _mergeApart(output.path, temp.path, total);
  await temp.delete(recursive: true);
  onProgress(1);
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

bool hlsMarkupGlitch(File file) {
  final reader = file.openSync();
  final Uint8List head;
  try {
    head = reader.readSync(64);
  } finally {
    reader.closeSync();
  }
  final text = utf8
      .decode(head, allowMalformed: true)
      .replaceFirst('\u{feff}', '')
      .trimLeft()
      .toLowerCase();
  return text.startsWith('<!doctype') ||
      text.startsWith('<html') ||
      text.startsWith('<head') ||
      text.startsWith('<body');
}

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

String? selectHlsVariantGlitch(String playlistUrl, String body) {
  final lines = body.split('\n');
  String? bestUrl;
  var bestBandwidth = -1;
  int? pendingBandwidth;

  for (final rawLine in lines) {
    final line = rawLine.trim();
    if (line.isEmpty) continue;
    if (line.toUpperCase().startsWith('#EXT-X-STREAM-INF:')) {
      final bandwidth = RegExp(
        r'(?:^|,)BANDWIDTH=(\d+)',
        caseSensitive: false,
      ).firstMatch(line)?.group(1);
      pendingBandwidth = int.tryParse(bandwidth ?? '') ?? 0;
      continue;
    }
    if (pendingBandwidth == null || line.startsWith('#')) continue;

    final resolved = resolveHlsReferenceGlitch(playlistUrl, line);
    if (bestUrl == null || pendingBandwidth >= bestBandwidth) {
      bestUrl = resolved;
      bestBandwidth = pendingBandwidth;
    }
    pendingBandwidth = null;
  }
  return bestUrl;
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
