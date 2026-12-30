import 'package:mangayomi/models/manga.dart'; // GLITCH
import 'package:flutter/foundation.dart'; // GLITCH
import 'package:crypto/crypto.dart'; // GLITCH
import 'dart:ui' as ui; // GLITCH
import 'package:mangayomi/utils/constant.dart'; // GLITCH
import 'package:extended_image/extended_image.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';
import 'package:mangayomi/services/http/custom_extended_image_provider.dart';

/// Default upper bound on the encoded byte size of a thumbnail-sized cover
/// after `ExtendedResizeImage` resamples. 200 KB roughly maps to a 400x600
/// JPEG / WebP — sharp enough at typical grid / list display sizes on
/// high-DPR screens, while keeping the *decoded* RAM footprint small (the
/// resampled image goes into Flutter's `imageCache` decoded, where every
/// saved KB matters).
const int _coverMaxBytes = 200 << 10;

/// Returns an `ImageProvider` for a manga / anime cover URL that decodes at
/// thumbnail resolution rather than the source resolution.
///
/// Source covers are commonly 720x1080 or larger (~3 MB decoded RGBA per
/// cover). When used directly in a library grid or list, every visible
/// thumbnail fills `imageCache` with a 3 MB blob even though it renders at
/// ~150x220 logical pixels. Wrapping the provider in `ExtendedResizeImage`
/// instructs the decoder to resample to a much smaller bitmap before it
/// hits the cache, so the same in-memory budget holds far more thumbnails
/// and scrolling stops thrashing.
///
/// Use this for thumbnail call sites (library grid / list, browse search
/// cards, tracker results, calendar, etc.). Do *not* use it for large hero
/// covers (manga detail page) or for reader pages, which need full
/// resolution.
ImageProvider coverProvider(
  String url, {
  Map<String, String>? headers,
  int maxBytes = _coverMaxBytes,
  bool cache = true,
  Duration? cacheMaxAge,
}) {
  // GLITCH
  if (url.trim().isEmpty) return const AssetImage(transparentAsset);
  return thumbnailProviderGlitch(
    CustomExtendedNetworkImageProvider(
      url,
      headers: headers,
      cache: cache,
      cacheMaxAge: cacheMaxAge,
      // A cover from a host that does not answer gives up and shows its
      // title, rather than staying an empty tile for minutes.
      timeLimit: const Duration(seconds: 20),
    ),
  ); // GLITCH
}

Widget cachedNetworkImage({
  Map<String, String>? headers,
  required String imageUrl,
  required double? width,
  required double? height,
  required BoxFit? fit,
  AlignmentGeometry? alignment,
  bool useCustomNetworkImage = true,
  Widget errorWidget = const Icon(Symbols.error_rounded, fill: 1, size: 50),
}) {
  // GLITCH
  if (imageUrl.trim().isEmpty) return SizedBox(width: width, height: height);
  return ExtendedImage(
    image: ExtendedResizeImage( // GLITCH
      useCustomNetworkImage
          ? CustomExtendedNetworkImageProvider(imageUrl, headers: headers)
          : ExtendedNetworkImageProvider(imageUrl, headers: headers),
      maxBytes: null,
      width: thumbnailWidthGlitch,
      height: thumbnailHeightGlitch,
      policy: ResizeImagePolicy.fit,
    ),
    width: width,
    height: height,
    fit: fit,
    filterQuality: FilterQuality.medium,
    mode: ExtendedImageMode.none,
    handleLoadingProgress: true,
    loadStateChanged: (state) {
      if (state.extendedImageLoadState == LoadState.failed) {
        return errorWidget;
      }
      return null;
    },
  );
}

Widget cachedCompressedNetworkImage({
  Map<String, String>? headers,
  required String imageUrl,
  required double? width,
  required double? height,
  required BoxFit? fit,
  AlignmentGeometry? alignment,
  bool useCustomNetworkImage = true,
  Widget errorWidget = const Icon(Symbols.error_rounded, fill: 1, size: 50),
  int maxBytes = 5 << 10,
}) {
  return ExtendedImage(
    image: ExtendedResizeImage(
      useCustomNetworkImage
          ? CustomExtendedNetworkImageProvider(imageUrl, headers: headers)
          : ExtendedNetworkImageProvider(imageUrl, headers: headers),
      maxBytes: maxBytes,
    ),
    width: width,
    height: height,
    fit: fit,
    filterQuality: FilterQuality.medium,
    mode: ExtendedImageMode.none,
    handleLoadingProgress: true,
    clearMemoryCacheWhenDispose: true,
    loadStateChanged: (state) {
      if (state.extendedImageLoadState == LoadState.failed) {
        return errorWidget;
      }
      return null;
    },
  );
}

// GLITCH
const thumbnailWidthGlitch = 400;
const thumbnailHeightGlitch = 600;

ImageProvider thumbnailProviderGlitch(ImageProvider provider) => ResizeImage(
  provider,
  width: thumbnailWidthGlitch,
  height: thumbnailHeightGlitch,
  policy: ResizeImagePolicy.fit,
  allowUpscaling: false,
);

// GLITCH
final _coverProviders =
    Expando<({List<int> bytes, int? id, ImageProvider provider})>();

final _coverByManga = <int, ({Uint8List bytes, ImageProvider provider})>{};

const _maxCachedCoverBytes = 64 * 1024;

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
  if (known != null && listEquals(known.bytes, data)) {
    _coverProviders[entry] = (bytes: bytes, id: id, provider: known.provider);
    return known.provider;
  }
  final provider = thumbnailProviderGlitch(
    CustomCoverMemoryImage(data, mangaId: id),
  );
  _coverProviders[entry] = (bytes: bytes, id: id, provider: provider);
  if (id != null && data.length <= _maxCachedCoverBytes) {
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

// GLITCH
Widget cachedCoverImageGlitch({
  Map<String, String>? headers,
  required String imageUrl,
  required double? width,
  required double? height,
  required BoxFit? fit,
  bool useCustomNetworkImage = true,
  Widget errorWidget = const Icon(Symbols.error_rounded, size: 50),
}) {
  if (imageUrl.trim().isEmpty) return SizedBox(width: width, height: height);
  return Image(
    image: useCustomNetworkImage
        ? coverProvider(imageUrl, headers: headers)
        : thumbnailProviderGlitch(
            ExtendedNetworkImageProvider(imageUrl, headers: headers),
          ),
    width: width,
    height: height,
    fit: fit,
    gaplessPlayback: true,
    filterQuality: FilterQuality.medium,
    errorBuilder: (_, _, _) => SizedBox(
      width: width,
      height: height,
      child: Center(child: errorWidget),
    ),
  );
}
