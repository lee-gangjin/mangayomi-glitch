part of '../../../services/http/custom_extended_image_provider.dart';

typedef _CachedImageGlitch = ({File? file, Uint8List? bytes});

final _imageFilesGlitch = <String, Future<_CachedImageGlitch>>{};

final _cacheDirectoriesGlitch = <String?, Future<Directory>>{};

@visibleForTesting
void resetImageCacheDirectoriesGlitch() => _cacheDirectoriesGlitch.clear();

Future<Directory> _cacheDirectoryGlitch(String? folder) =>
    _cacheDirectoriesGlitch[folder] ??= StorageProvider()
        .createCacheDirectory(folder)
        .catchError((Object error) {
          _cacheDirectoriesGlitch.remove(folder);
          throw error;
        });

Future<_CachedImageGlitch> _cachedImageGlitch(
  CustomExtendedNetworkImageProvider provider,
  StreamController<ImageChunkEvent>? events,
  String key,
) async {
  final directory = await _cacheDirectoryGlitch(provider.imageCacheFolderName);
  final file = File(join(directory.path, key));
  final pending = _imageFilesGlitch[file.path];
  if (pending != null) return pending;
  final future = _readOrDownloadImageGlitch(provider, events, file, key);
  _imageFilesGlitch[file.path] = future;
  try {
    return await future;
  } finally {
    _imageFilesGlitch.remove(file.path);
  }
}

Future<_CachedImageGlitch> _readOrDownloadImageGlitch(
  CustomExtendedNetworkImageProvider provider,
  StreamController<ImageChunkEvent>? events,
  File file,
  String key,
) async {
  final stat = await file.stat();
  final now = DateTime.now();
  if (stat.type == FileSystemEntityType.file &&
      stat.size > 0 &&
      (provider.cacheMaxAge == null ||
          now.difference(stat.modified) <= provider.cacheMaxAge!)) {
    if (now.difference(stat.modified) > const Duration(minutes: 10)) {
      unawaited(file.setLastModified(now).catchError((_) {}));
    }
    return (file: file, bytes: null);
  }
  if (stat.type == FileSystemEntityType.file) {
    try {
      await file.delete();
    } catch (_) {}
  }
  final bytes = await provider._loadNetworkWithDeduplication(
    provider,
    events,
    key,
  );
  if (bytes == null || bytes.isEmpty) return (file: null, bytes: null);
  Directory? temporary;
  try {
    await file.parent.create(recursive: true);
    temporary = await file.parent.createTemp('.image-');
    final staged = File(join(temporary.path, 'data'));
    await staged.writeAsBytes(bytes);
    await staged.rename(file.path);
    _CacheManager.evictOldestIfNeededThrottled(file.parent);
    return (file: file, bytes: bytes);
  } catch (_) {
    _cacheDirectoriesGlitch.remove(provider.imageCacheFolderName);
    return (file: null, bytes: bytes);
  } finally {
    if (temporary != null) {
      try {
        await temporary.delete(recursive: true);
      } catch (_) {}
    }
  }
}

Future<File?> loadImageFileGlitch(
  ImageProvider provider, {
  ValueChanged<ImageChunkEvent>? onChunk,
}) async {
  if (provider is! CustomExtendedNetworkImageProvider || !provider.cache) {
    return null;
  }
  final events = onChunk == null ? null : StreamController<ImageChunkEvent>();
  final subscription = events?.stream.listen(onChunk);
  try {
    final result = await _cachedImageGlitch(
      provider,
      events,
      provider.cacheKey ??
          keyToMd5(
            CustomExtendedNetworkImageProvider.normalizeCacheUrl(provider.url),
          ),
    );
    return result.file;
  } catch (_) {
    return null;
  } finally {
    await subscription?.cancel();
    if (events != null) unawaited(events.close());
  }
}

Future<Uint8List?> _cachedBytesGlitch(
  CustomExtendedNetworkImageProvider key,
  StreamController<ImageChunkEvent>? events,
  String cacheKey,
) async {
  final result = await _cachedImageGlitch(key, events, cacheKey);
  return result.bytes ?? await result.file?.readAsBytes();
}

Future<ui.Codec?> _cachedCodecGlitch(
  CustomExtendedNetworkImageProvider key,
  StreamController<ImageChunkEvent>? events,
  String cacheKey,
  ImageDecoderCallback decode,
) async {
  final result = await _cachedImageGlitch(key, events, cacheKey);
  final file = result.file;
  if (result.bytes == null && file != null && !key.cacheRawData) {
    try {
      return await decode(await ui.ImmutableBuffer.fromFilePath(file.path));
    } catch (_) {}
  }
  final data = result.bytes ?? await file?.readAsBytes();
  if (data == null) return null;
  try {
    return await key.instantiateImageCodec(data, decode);
  } catch (_) {
    if (result.bytes != null) return null;
    try {
      await file?.delete();
    } catch (_) {}
    return _cachedCodecGlitch(key, events, cacheKey, decode);
  }
}

final _leftGlitch = Expando<Completer<void>>();

class _WatchedGlitch extends MultiFrameImageStreamCompleter {
  _WatchedGlitch(
    StreamController<ImageChunkEvent> events, {
    required super.codec,
    required super.scale,
    super.debugLabel,
    super.chunkEvents,
    super.informationCollector,
  }) : _left = _leftGlitch[events] = Completer<void>();

  final Completer<void> _left;
  var _watched = false;
  var _listeners = 0;
  var _kept = 0;

  @override
  ImageStreamCompleterHandle keepAlive() {
    _kept++;
    return super.keepAlive();
  }

  @override
  void addListener(ImageStreamListener listener) {
    if (++_listeners > 1) _watched = true;
    super.addListener(listener);
  }

  @override
  void removeListener(ImageStreamListener listener) {
    super.removeListener(listener);
    if (--_listeners <= 1 && _watched && _kept <= 1 && !_left.isCompleted) {
      _left.complete();
    }
  }
}

bool _markupGlitch(Uint8List bytes) {
  for (final byte in bytes.take(64)) {
    if (byte == 0x3c) return true;
    if (byte > 0x20) return false;
  }
  return false;
}
