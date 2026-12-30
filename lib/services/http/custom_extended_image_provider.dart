import 'package:mangayomi/glitch/services/http/sni_fragment_glitch.dart'; // GLITCH
import 'package:mangayomi/services/http/m_client.dart'; // GLITCH
import 'package:mangayomi/glitch/services/http/cloudflare_headers_glitch.dart'; // GLITCH
// ignore_for_file: non_nullable_equals_parameter, depend_on_referenced_packages, implementation_imports
import 'package:mangayomi/glitch/eval/mihon/text_page_glitch.dart'; // GLITCH
import 'package:mangayomi/glitch/services/http/request_pace_glitch.dart'; // GLITCH
import 'package:mangayomi/glitch/services/http/webview_fetch_glitch.dart'; // GLITCH
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';
import 'dart:ui' as ui show Codec, ImmutableBuffer;

import 'package:extended_image_library/src/extended_image_provider.dart';
import 'package:extended_image_library/src/platform.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:http_client_helper/http_client_helper.dart';
import 'package:mangayomi/providers/storage_provider.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:mangayomi/utils/avif.dart';
import 'package:path/path.dart';
import 'package:extended_image_library/src/network/extended_network_image_provider.dart'
    as image_provider;

// NOTE: encoded image bytes are intentionally NOT cached in memory here.
// The on-disk cache plus Flutter's decoded imageCache already cover repeat
// loads; an extra encoded-bytes layer only added ~50MB of resident memory.

@visibleForTesting
void evictOldestFiles(String path, int maxSize) {
  final files = <(String, FileStat)>[];
  var size = 0;
  for (final entity in Directory(path).listSync(recursive: true)) {
    if (entity is! File) continue;
    final stat = entity.statSync();
    if (stat.type != FileSystemEntityType.file) continue;
    files.add((entity.path, stat));
    size += stat.size;
  }
  if (size <= maxSize) return;
  DateTime last(FileStat stat) =>
      stat.accessed.isAfter(stat.modified) ? stat.accessed : stat.modified;
  files.sort((a, b) => last(a.$2).compareTo(last(b.$2)));
  for (final (file, stat) in files) {
    if (size <= maxSize) break;
    try {
      File(file).deleteSync();
      size -= stat.size;
    } catch (e) {
      if (kDebugMode) print('Failed to delete cache file: $e');
    }
  }
}

/// Global cache manager
class _CacheManager {
  static const _maxCacheSize = 500 * 1024 * 1024; // 500MB
  static final Map<String, DateTime> _lastEvictionCheck = {};
  static const _evictionThrottleInterval = Duration(minutes: 10);
  static bool _isEvicting = false;

  /// Triggers cache eviction asynchronously in the background without blocking the UI
  static void evictOldestIfNeededThrottled(Directory cacheDir) {
    final now = DateTime.now();
    final lastCheck = _lastEvictionCheck[cacheDir.path];
    if (lastCheck != null &&
        now.difference(lastCheck) < _evictionThrottleInterval) {
      return;
    }
    _lastEvictionCheck[cacheDir.path] = now;
    unawaited(evictOldestIfNeeded(cacheDir));
  }

  static Future<void> evictOldestIfNeeded(Directory cacheDir) async {
    if (_isEvicting) return;
    _isEvicting = true;
    try {
      final path = cacheDir.path;
      if (!await cacheDir.exists()) return;
      await Isolate.run(() => evictOldestFiles(path, _maxCacheSize));
    } catch (e) {
      if (kDebugMode) print('Error during cache eviction: $e');
    } finally {
      _isEvicting = false;
    }
  }
}

class CustomExtendedNetworkImageProvider
    extends ImageProvider<image_provider.ExtendedNetworkImageProvider>
    with ExtendedImageProvider<image_provider.ExtendedNetworkImageProvider>
    implements image_provider.ExtendedNetworkImageProvider {
  /// Deduplication map for in-flight image downloads to prevent multiple concurrent HTTP GET requests for the same URL
  static final Map<String, Future<Uint8List?>> _inFlightRequests = {};

  /// When each recently failed bounded image may be asked for again. A
  /// failed image is dropped from the image cache, so every rebuild of a
  /// tile showing it would otherwise start another round of attempts at a
  /// host that does not answer, the tile empty all the while.
  static final Map<String, DateTime> _failedUntil = {};
  static const Duration _failureMemo = Duration(minutes: 2);

  /// Normalizes loopback proxy URLs (`http://127.0.0.1:<port>/image/<token>`)
  /// by stripping the dynamic port so deterministic proxy tokens hit the same
  /// disk cache entry across app restarts.
  static String normalizeCacheUrl(String rawUrl) {
    final uri = Uri.tryParse(rawUrl);
    if (uri != null &&
        (uri.host == '127.0.0.1' ||
            uri.host == 'localhost' ||
            uri.host == '::1') &&
        uri.path.startsWith('/image/')) {
      return 'http://127.0.0.1${uri.path}${uri.hasQuery ? '?${uri.query}' : ''}';
    }
    return rawUrl;
  }

  /// The file [url] was downloaded to by a provider caching under
  /// [imageCacheFolderName], or null while it is not there.
  ///
  /// The provider's own place and name: the reader looking it up elsewhere,
  /// or under the raw url when the provider strips a loopback proxy's port,
  /// never found it, and so the page was decoded and encoded again.
  static Future<File?> findCachedFile(
    String url,
    String? imageCacheFolderName,
  ) async {
    final directory = await StorageProvider().getCacheDirectory(
      imageCacheFolderName,
    );
    final file = File(
      join(directory.path, keyToMd5(normalizeCacheUrl(url.trim()))),
    );
    return await file.exists() ? file : null;
  }

  /// Decode Base64 or URL-encoded data URI (e.g. data:image/gif;base64,...)
  static Uint8List? tryDecodeDataUri(String url) {
    if (!url.startsWith('data:')) return null;
    try {
      final commaIndex = url.indexOf(',');
      if (commaIndex != -1) {
        final headerPart = url.substring(0, commaIndex);
        final dataPart = url.substring(commaIndex + 1);
        if (headerPart.contains(';base64')) {
          return base64Decode(dataPart.replaceAll(RegExp(r'\s+'), ''));
        } else {
          return utf8.encode(Uri.decodeComponent(dataPart)); // GLITCH
        }
      }
    } catch (_) {}
    return null;
  }

  /// Creates an object that fetches the image at the given URL.
  ///
  /// The arguments must not be null.
  CustomExtendedNetworkImageProvider(
    this.url, {
    this.pageResolverGlitch, // GLITCH
    this.scale = 1.0,
    this.headers,
    this.cache = true,
    this.retries = 3,
    this.timeLimit,
    this.timeRetry = const Duration(milliseconds: 100),
    this.cacheKey,
    this.printError = true,
    this.cacheRawData = false,
    this.cancelToken,
    this.imageCacheName,
    this.imageCacheFolderName,
    this.cacheMaxAge = const Duration(days: 30),
    this.showCloudFlareError = false,
  });

  /// The name of [ImageCache], you can define custom [ImageCache] to store this provider.
  @override
  final String? imageCacheName;

  /// Whether cache raw data if you need to get raw data directly.
  /// For example, we need raw image data to edit,
  /// but [ui.Image.toByteData()] is very slow. So we cache the image
  /// data here.
  @override
  final bool cacheRawData;

  /// How long one attempt may wait for the server's answer; unbounded when
  /// null.
  @override
  final Duration? timeLimit;

  /// The time to retry to request
  @override
  final int retries;

  /// The time duration to retry to request
  @override
  final Duration timeRetry;

  /// Whether cache image to local
  @override
  final bool cache;

  /// The URL from which the image will be fetched.
  @override
  final String url;
  final Future<(Uri, Map<String, String>?)> Function()? pageResolverGlitch; // GLITCH

  /// The scale to place in the [ImageInfo] object of the image.
  @override
  final double scale;

  /// The HTTP headers that will be used with [HttpClient.get] to fetch image from network.
  @override
  final Map<String, String>? headers;

  /// The token to cancel network request
  @override
  final CancellationToken? cancelToken;

  /// Custom cache key
  @override
  final String? cacheKey;

  /// print error
  @override
  final bool printError;

  /// The max duration to cache image.
  /// After this time the cache is expired and the image is reloaded.
  @override
  final Duration? cacheMaxAge;

  final bool showCloudFlareError;

  final String? imageCacheFolderName;

  @override
  ImageStreamCompleter loadImage(
    image_provider.ExtendedNetworkImageProvider key,
    ImageDecoderCallback decode,
  ) {
    // Ownership of this controller is handed off to [_loadAsync]; it is that
    // method's responsibility to close the controller's stream when the image
    // has been loaded or an error is thrown.
    final StreamController<ImageChunkEvent> chunkEvents =
        StreamController<ImageChunkEvent>();

    return _WatchedGlitch(chunkEvents, // GLITCH
      codec: _loadAsync(
        key as CustomExtendedNetworkImageProvider,
        chunkEvents,
        decode,
      ),
      scale: key.scale,
      chunkEvents: chunkEvents.stream,
      debugLabel: key.url,
      informationCollector: () {
        return <DiagnosticsNode>[
          DiagnosticsProperty<ImageProvider>('Image provider', this),
          DiagnosticsProperty<image_provider.ExtendedNetworkImageProvider>(
            'Image key',
            key,
          ),
        ];
      },
    );
  }

  @override
  Future<CustomExtendedNetworkImageProvider> obtainKey(
    ImageConfiguration configuration,
  ) {
    return SynchronousFuture<CustomExtendedNetworkImageProvider>(this);
  }

  @override
  Future<bool> evict({
    ImageCache? cache,
    ImageConfiguration configuration = ImageConfiguration.empty,
    bool includeLive = true,
  }) async {
    final String md5Key = cacheKey ?? keyToMd5(normalizeCacheUrl(url));
    try {
      final Directory cacheImagesDirectory = await StorageProvider()
          .createCacheDirectory(imageCacheFolderName);
      final File cacheFile = File(join(cacheImagesDirectory.path, md5Key));
      if (await cacheFile.exists()) {
        await cacheFile.delete();
      }
    } catch (_) {}
    return super.evict(
      cache: cache,
      configuration: configuration,
      includeLive: includeLive,
    );
  }

  @override
  Future<ui.Codec> instantiateImageCodec(
    Uint8List data,
    ImageDecoderCallback decode,
  ) async {
    try {
      return await super.instantiateImageCodec(data, decode);
    } catch (_) {
      if (!Platform.isIOS || !isAvifImage(data)) rethrow;
      final png = await decodeAvifToPng(data);
      return decode(await ui.ImmutableBuffer.fromUint8List(png));
    }
  }

  Future<ui.Codec> _loadAsync(
    CustomExtendedNetworkImageProvider key,
    StreamController<ImageChunkEvent> chunkEvents,
    ImageDecoderCallback decode,
  ) async {
    assert(key == this);
    if (key.url.startsWith('data:')) {
      final dataUriBytes = tryDecodeDataUri(key.url);
      if (dataUriBytes != null) {
        try {
          return await instantiateImageCodec(dataUriBytes, decode);
        } catch (e) {
          return Future<ui.Codec>.error(
            StateError('Failed to load data URI $url: $e'),
          );
        }
      }
    }

    final String md5Key = cacheKey ?? keyToMd5(normalizeCacheUrl(key.url));
    final failedUntil = _failedUntil[md5Key];
    if (failedUntil != null) {
      if (DateTime.now().isBefore(failedUntil)) {
        return Future<ui.Codec>.error(
          StateError('Failed to load $url recently; not retried yet.'),
        );
      }
      _failedUntil.remove(md5Key);
    }
    ui.Codec? result;
    // Kept so the final error, if any, says why instead of just "failed" —
    // both attempts below were previously swallowing the real exception.
    Object? lastError;
    if (cache) {
      try {
        result = await _cachedCodecGlitch(key, chunkEvents, md5Key, decode); // GLITCH
      } catch (e) {
        lastError = e;
        if (kDebugMode) {
          print(e);
        }
      }
    }

    // Without a cache file the cache path has already asked the network,
    // and a failed download comes back as null rather than an error: asking
    // again would only make a dead host take twice as long to give up. The
    // network is tried here when there is no cache, or when the cache path
    // itself failed (an unreadable file, a corrupt image).
    if (result == null && (!cache || lastError != null)) {
      try {
        final Uint8List? data = await _loadNetworkWithDeduplication(
          key,
          chunkEvents,
          md5Key,
        );
        if (data != null) {
          result = await instantiateImageCodec(data, decode);
        }
      } catch (e) {
        lastError = e;
        if (kDebugMode) {
          print(e);
        }
      }
    }

    //Failed to load
    if (result == null) {
      if (timeLimit != null && _leftGlitch[chunkEvents]?.isCompleted != true) { // GLITCH
        _failedUntil[md5Key] = DateTime.now().add(_failureMemo);
      }
      //result = await ui.instantiateImageCodec(kTransparentImage);
      return Future<ui.Codec>.error(
        StateError(
          'Failed to load $url.${lastError != null ? ' Cause: $lastError' : ''}',
        ),
      );
    }

    return result;
  }

  /// Helper to deduplicate in-flight network downloads for non-cached or fallback requests
  Future<Uint8List?> _loadNetworkWithDeduplication(
    CustomExtendedNetworkImageProvider key,
    StreamController<ImageChunkEvent>? chunkEvents,
    String md5Key,
  ) async {
    final existingRequest = _inFlightRequests[md5Key];
    if (existingRequest != null) {
      return await existingRequest;
    }

    final future = _loadNetwork(key, chunkEvents);
    _inFlightRequests[md5Key] = future;
    try {
      return await future;
    } finally {
      _inFlightRequests.remove(md5Key);
    }
  }

  /// Get the image from network.
  Future<Uint8List?> _loadNetwork(
    CustomExtendedNetworkImageProvider key,
    StreamController<ImageChunkEvent>? chunkEvents,
  ) async {
    if (isMihonTextPageGlitch(key.url)) return mihonTextPageGlitch(key.url); // GLITCH
    if (key.url.startsWith('data:')) {
      return tryDecodeDataUri(key.url);
    }
    try {
      final (resolved, own) = await key.pageResolverGlitch?.call() ?? (Uri.base.resolve(key.url), null); // GLITCH
      if (resolved.scheme == 'mihon-drawing') return await mihonTextPageGlitch(resolved.toString()); // GLITCH
      final StreamedResponse? response = await _tryGetResponse(resolved, own, chunkEvents); // GLITCH

      if (response == null || response.statusCode != HttpStatus.ok) {
        unawaited(response?.stream.listen(null).cancel());
        return null;
      }

      final int total = response.contentLength ?? 0;
      final BytesBuilder bytesBuilder = BytesBuilder(copy: false);
      int received = 0;

      await for (final chunk in response.stream) {
        bytesBuilder.add(chunk);
        received += chunk.length;
        chunkEvents?.add(
          ImageChunkEvent(
            cumulativeBytesLoaded: received,
            expectedTotalBytes: total > 0 ? total : null,
          ),
        );
      }

      final Uint8List bytes = bytesBuilder.takeBytes();
      if (_markupGlitch(bytes)) return null; // GLITCH
      if (bytes.isEmpty) {
        return await Future<Uint8List>.error(
          StateError('NetworkImage is an empty file: $resolved'),
        );
      }

      return bytes;
    } on OperationCanceledError catch (_) {
      if (kDebugMode) {
        print('User cancel request $url.');
      }
      return Future<Uint8List>.error(StateError('User cancel request $url.'));
    } catch (e) {
      if (kDebugMode) {
        print(e);
      }
    } finally {
      await chunkEvents?.close();
    }
    return null;
  }

  Future<StreamedResponse> _getResponse(Uri resolved, Map<String, String>? own) async { // GLITCH
    // Optimize headers for better caching and compression
    final optimizedHeaders = {
      ...imageHeadersGlitch(headers, own), // GLITCH
      'Accept-Encoding': 'gzip, deflate, br',
      'Accept': 'image/webp,image/apng,image/svg+xml,image/*,*/*;q=0.8',
      'Connection': 'keep-alive',
    };

    var request = Request('GET', resolved);
    request.headers.addAll(optimizedHeaders);
    if (request.headers['User-Agent'] == 'Aidoku') {
      request.headers['User-Agent'] = settingsRepository.current.userAgent!;
    }
    // GLITCH
    StreamedResponse response = await imageHttpClientGlitch(
      showCloudFlareError: showCloudFlareError,
    ).send(request);

    if (await webviewImageGlitch(response, resolved, optimizedHeaders) case final passed?) { // GLITCH
      await response.stream.listen(null).cancel(); // GLITCH
      return passed; // GLITCH
    } // GLITCH
    if (imageRetryWithDartGlitch(response.statusCode)) { // GLITCH
      await response.stream.listen(null).cancel(); // GLITCH
      final retryRequest = Request('GET', resolved);
      retryRequest.headers.addAll(optimizedHeaders);
      await SourcePaceGlitch.of(headers)?.wait(resolved); // GLITCH
      final res = await imageHttpClientGlitch( // GLITCH
        useDartHttpClient: true,
        showCloudFlareError: showCloudFlareError,
      ).send(retryRequest);
      return res;
    }

    return response;
  }

  // Http get with cancel, exponential backoff retry
  Future<StreamedResponse?> _tryGetResponse(Uri resolved, Map<String, String>? own, [Object? events]) async { // GLITCH
    cancelToken?.throwIfCancellationRequested();

    int attempt = 0;
    while (attempt < retries) {
      try {
        // Bounded when a limit is set: a host that never answers otherwise
        // holds the image in its loading state for as long as the system's
        // own connection timeout, once per attempt.
        await SourcePaceGlitch.of(headers)?.wait(resolved); // GLITCH
        final response = SourcePaceGlitch.send(SourcePaceGlitch.of(headers), resolved, (url, next) => _getResponse(url, next ?? own), timeLimit == null || events == null ? null : _leftGlitch[events]?.future); // GLITCH
        return await CancellationTokenSource.register(
          cancelToken,
          timeLimit == null ? response : response.timeout(timeLimit!),
        );
      } catch (e) {
        attempt++;
        if (attempt >= retries) {
          rethrow;
        }

        // Exponential backoff: 100ms, 200ms, 400ms, 800ms, etc.
        final backoffDelay = Duration(
          milliseconds: timeRetry.inMilliseconds * (1 << attempt),
        );

        if (kDebugMode) {
          print(
            'Retry attempt $attempt/$retries after ${backoffDelay.inMilliseconds}ms',
          );
        }

        await Future.delayed(backoffDelay);
        cancelToken?.throwIfCancellationRequested();
      }
    }

    return null;
  }

  @override
  bool operator ==(dynamic other) {
    if (other.runtimeType != runtimeType) {
      return false;
    }
    return other is CustomExtendedNetworkImageProvider &&
        url == other.url &&
        scale == other.scale &&
        cacheRawData == other.cacheRawData &&
        cancelToken == other.cancelToken &&
        cache == other.cache &&
        cacheKey == other.cacheKey &&
        //headers == other.headers &&
        imageCacheName == other.imageCacheName;
  }

  @override
  int get hashCode => Object.hash(
    url,
    scale,
    cacheRawData,
    cancelToken,
    cache,
    cacheKey,
    //headers,
    imageCacheName,
  );

  @override
  String toString() => '$runtimeType("$url", scale: $scale)';

  @override
  /// Get network image data from cached
  Future<Uint8List?> getNetworkImageData({
    StreamController<ImageChunkEvent>? chunkEvents,
  }) async {
    if (url.startsWith('data:')) {
      return tryDecodeDataUri(url);
    }

    final String uId = cacheKey ?? keyToMd5(normalizeCacheUrl(url));

    if (cache) {
      return await _cachedBytesGlitch(this, chunkEvents, uId);
    }

    return await _loadNetworkWithDeduplication(this, chunkEvents, uId);
  }

  @override
  WebHtmlElementStrategy get webHtmlElementStrategy =>
      WebHtmlElementStrategy.fallback;
}

// GLITCH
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
  ImageDecoderCallback decode, {
  bool retry = true,
}) async {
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
    if (result.bytes != null || !retry) return null;
    try {
      await file?.delete();
    } catch (_) {}
    return _cachedCodecGlitch(key, events, cacheKey, decode, retry: false);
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

// GLITCH
Object? _configuration;
final _clients = <(bool, bool), Client>{};

Client imageHttpClientGlitch({
  required bool showCloudFlareError,
  bool useDartHttpClient = false,
}) {
  final settings = settingsRepository.currentOrNull;
  final configuration = (
    settings?.doHEnabled,
    settings?.doHProviderId,
    settings?.customDohUrl,
    customDns,
    GlitchSniProxy.port,
  );
  if (_configuration != configuration) {
    _configuration = configuration;
    _clients.clear();
  }
  return _clients.putIfAbsent(
    (showCloudFlareError, useDartHttpClient),
    () => MClient.init(
      showCloudFlareError: showCloudFlareError,
      reqcopyWith: useDartHttpClient ? {'useDartHttpClient': true} : null,
    ),
  );
}

bool imageRetryWithDartGlitch(int status) => status == 403 || status >= 500;
