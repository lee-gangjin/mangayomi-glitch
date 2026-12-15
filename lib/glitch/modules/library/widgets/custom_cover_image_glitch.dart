import 'dart:ui' as ui;

import 'package:crypto/crypto.dart';

import 'package:mangayomi/glitch/utils/thumbnail_provider_glitch.dart';

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:mangayomi/models/manga.dart';

final _coverProviders =
    Expando<({List<int> bytes, int? id, ImageProvider provider})>();

final _coverByManga = <int, ({Uint8List bytes, ImageProvider provider})>{};

bool sameCoverSampleGlitch(Uint8List a, Uint8List b) {
  final n = a.length;
  if (n != b.length) return false;
  bool same(int start, int length) {
    for (var i = start; i < start + length && i < n; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  if (!same(0, 1024) || !same(n > 1024 ? n - 1024 : 0, 1024)) return false;
  for (var w = 1; w < 64; w++) {
    if (!same(n * w ~/ 64, 64)) return false;
  }
  return true;
}

ImageProvider glitchCustomCoverProvider(Manga entry) {
  final bytes = entry.customCoverImage!;
  final cached = _coverProviders[entry];
  if (cached != null &&
      identical(cached.bytes, bytes) &&
      cached.id == entry.id) {
    return cached.provider;
  }
  final data = bytes is Uint8List ? bytes : Uint8List.fromList(bytes);
  final id = entry.id;
  final known = id == null ? null : _coverByManga[id];
  if (known != null && sameCoverSampleGlitch(known.bytes, data)) {
    _coverProviders[entry] = (bytes: bytes, id: id, provider: known.provider);
    return known.provider;
  }
  final provider = thumbnailProviderGlitch(
    CustomCoverMemoryImage(data, mangaId: id),
  );
  _coverProviders[entry] = (bytes: bytes, id: id, provider: provider);
  if (id != null) {
    _coverByManga.remove(id);
    if (_coverByManga.length >= 256) {
      _coverByManga.remove(_coverByManga.keys.first);
    }
    _coverByManga[id] = (bytes: data, provider: provider);
  }
  return provider;
}

final _coverDigests = Expando<Future<String>>();
Future<void> _digestTail = Future<void>.value();

String _digestCover(Uint8List bytes) => sha256.convert(bytes).toString();

Future<String> _coverDigest(Uint8List bytes) => _coverDigests[bytes] ??= () {
  final result = _digestTail.then(
    (_) => compute(_digestCover, bytes, debugLabel: 'glitch-cover-key'),
  );
  _digestTail = result.then<void>((_) {}, onError: (Object _, StackTrace _) {});
  return result;
}();

@immutable
class CustomCoverKeyGlitch {
  const CustomCoverKeyGlitch(this.mangaId, this.digest, this.scale);

  final int? mangaId;
  final String digest;
  final double scale;

  @override
  bool operator ==(Object other) =>
      other is CustomCoverKeyGlitch &&
      other.mangaId == mangaId &&
      other.digest == digest &&
      other.scale == scale;

  @override
  int get hashCode => Object.hash(mangaId, digest, scale);
}

@immutable
class CustomCoverMemoryImage extends ImageProvider<CustomCoverKeyGlitch> {
  final Uint8List bytes;
  final int? mangaId;
  final double scale;

  const CustomCoverMemoryImage(
    this.bytes, {
    required this.mangaId,
    this.scale = 1.0,
  });

  @override
  Future<CustomCoverKeyGlitch> obtainKey(
    ImageConfiguration configuration,
  ) async => CustomCoverKeyGlitch(mangaId, await _coverDigest(bytes), scale);

  @override
  ImageStreamCompleter loadImage(
    CustomCoverKeyGlitch key,
    ImageDecoderCallback decode,
  ) {
    return MultiFrameImageStreamCompleter(
      codec: _loadAsync(decode),
      scale: key.scale,
      debugLabel: 'CustomCoverMemoryImage(manga $mangaId)',
    );
  }

  Future<ui.Codec> _loadAsync(ImageDecoderCallback decode) async =>
      decode(await ui.ImmutableBuffer.fromUint8List(bytes));

  @override
  bool operator ==(Object other) =>
      other is CustomCoverMemoryImage &&
      other.mangaId == mangaId &&
      identical(other.bytes, bytes) &&
      other.scale == scale;

  @override
  int get hashCode => Object.hash(mangaId, identityHashCode(bytes), scale);
}
