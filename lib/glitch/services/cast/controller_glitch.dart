import 'package:mangayomi/glitch/services/atomic_json_glitch.dart';
import 'package:mangayomi/glitch/services/cast/assistant_relay_glitch.dart';
import 'package:mangayomi/glitch/services/cast/cast_foreground_glitch.dart';
import 'package:mangayomi/glitch/services/upscale/cast_upscale_glitch.dart';
import 'package:mangayomi/glitch/services/upscale/upscale_glitch.dart';

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_chrome_cast/flutter_chrome_cast.dart' as cast;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
import 'package:mangayomi/glitch/services/cast/relay_glitch.dart';
import 'package:mangayomi/glitch/services/cast/transport_glitch.dart';
import 'package:mangayomi/glitch/services/cast/desktop_glitch.dart';
import 'package:mangayomi/services/http/m_client.dart';

export 'package:mangayomi/glitch/services/cast/transport_glitch.dart'
    show castNamespaceGlitch, castApplicationIdGlitch, castCustomReceiverGlitch;

bool get castSupportedGlitch =>
    defaultTargetPlatform == TargetPlatform.android ||
    defaultTargetPlatform == TargetPlatform.iOS ||
    defaultTargetPlatform == TargetPlatform.windows ||
    defaultTargetPlatform == TargetPlatform.macOS;

final castControllerProviderGlitch = Provider((ref) {
  late final CastControllerGlitch controller;
  controller = CastControllerGlitch(
    comicUpscaleMode: () =>
        ref
            .read(
              effectiveMangaUpscaleProviderGlitch(controller.content?.mangaId),
            )
            .asData
            ?.value
            .nativeMode ??
        0,
  );
  ref.onDispose(controller.dispose);
  return controller;
});

class CastContentGlitch {
  CastContentGlitch.comic({
    this.mangaId,
    required this.owner,
    required this.title,
    required this.pages,
    required this.page,
    required this.onPage,
    this.splitWidePages = false,
    this.splitRightFirst = false,
    this.rightToLeft = false,
    this.webtoon = false,
    this.previousChapter,
    this.nextChapter,
  }) : video = null;

  CastContentGlitch.video({
    this.mangaId,
    required this.owner,
    required this.title,
    required this.video,
    required this.position,
    required this.onStarted,
    required this.onProgress,
    required this.onStopped,
    this.headers = const {},
    this.previousChapter,
    this.nextChapter,
  });

  final int? mangaId;
  final String owner;
  final String title;
  final String? video;
  List<Future<File> Function()> pages = const [];
  int page = 0;
  bool splitWidePages = false;
  bool splitRightFirst = false;
  bool rightToLeft = false;
  bool webtoon = false;
  Map<String, String> headers = const {};
  Duration position = Duration.zero;
  ValueChanged<int>? onPage;
  Future<void> Function()? onStarted;
  void Function(Duration, Duration)? onProgress;
  Future<void> Function(Duration)? onStopped;
  final Future<bool> Function()? previousChapter;
  final Future<bool> Function()? nextChapter;
  bool get isComic => video == null;
}

class CastPreviewGlitch {
  const CastPreviewGlitch({
    required this.key,
    required this.title,
    required this.description,
    this.cover,
    this.headers = const {},
  });
  final String key;
  final String title;
  final String description;
  final String? cover;
  final Map<String, String> headers;
}

class CastControllerGlitch extends ChangeNotifier {
  CastControllerGlitch({
    this.preferencesFile,
    this.comicUpscaleMode,
    CastTransportGlitch? transport,
  }) : _transport =
           transport ??
           (Platform.isWindows || Platform.isMacOS
               ? DesktopCastTransportGlitch()
               : CastTransportGlitch());
  final CastTransportGlitch _transport;
  final int Function()? comicUpscaleMode;
  CastUpscaleGlitch? _upscale;
  final Future<File> Function()? preferencesFile;
  Future<void>? _preferences;
  bool touchpad = false;
  bool touchpadSupported = false;
  bool? _comicHasPrevious, _comicHasNext;
  (int?, int)? _chapterEdge;
  bool get comicHasPrevious => _comicHasPrevious ?? page > 0;
  bool get comicHasNext =>
      _comicHasNext ?? page + 1 < (content?.pages.length ?? 0);
  Timer? _dragTimer;
  double _dragPending = 0;
  bool _dragSending = false;
  CastPreviewGlitch? _preview;
  String? _shownPreview;
  Future<void>? _ready;
  final _subscriptions = <StreamSubscription<dynamic>>[];
  CastRelayGlitch? _relay;
  CastContentGlitch? content;
  String? _contentId;
  Uri? _videoUrl;
  String? _delegatedId;
  Uri? _delegatedOrigin;
  String? videoRoute;
  bool _loaded = false;
  bool _releaseWakelock = false;
  bool _disposed = false;
  int _epoch = 0;
  Completer<void>? _comicReady;
  bool busy = false;
  String? error;
  int page = 0;
  bool fitWidth = false;
  double comicWidth = 55;
  Duration position = Duration.zero;
  Duration duration = Duration.zero;
  bool playing = false;
  double volume = 1;
  bool get loaded => _loaded;
  bool get connected => _ready != null && _transport.connected;
  String? get deviceName =>
      _ready == null ? null : _transport.device?.friendlyName;
  List<cast.GoogleCastDevice> devices = [];
  bool ownsVideo(String owner) =>
      content?.owner == owner && content?.isComic == false;

  Future<File> _preferencesFile() async => preferencesFile != null
      ? preferencesFile!()
      : File(
          '${(await getApplicationSupportDirectory()).path}/glitch_cast_remote.json',
        );

  Future<void> loadRemotePreferences() => _preferences ??= () async {
    try {
      final data = jsonDecode(await (await _preferencesFile()).readAsString());
      touchpad = data is Map && data['touchpad'] == true;
      _changed();
    } catch (_) {}
  }();

  void resetRemotePreferences() {
    _preferences = null;
    touchpad = false;
  }

  Future<void> setTouchpad(bool value) async {
    await loadRemotePreferences();
    await writeJsonFileGlitch(await _preferencesFile(), {'touchpad': value});
    cancelComicDrag();
    touchpad = value;
    _changed();
  }

  void cancelComicDrag() {
    _dragTimer?.cancel();
    _dragTimer = null;
    _dragPending = 0;
  }

  void comicDrag(double screens) {
    if (!screens.isFinite || !loaded || !fitWidth || !touchpadSupported) return;
    _dragPending = (_dragPending + screens).clamp(-2, 2);
    if (_dragTimer != null || _dragSending) return;
    final epoch = _epoch;
    _dragTimer = Timer(const Duration(milliseconds: 33), () async {
      _dragTimer = null;
      if (epoch != _epoch || _dragPending == 0) return;
      final delta = _dragPending.clamp(-1.0, 1.0);
      _dragPending -= delta;
      _dragSending = true;
      try {
        await sendComicCommand({'type': 'SCROLL_BY', 'screens': delta});
      } catch (_) {
        if (epoch == _epoch) {
          error = 'connection';
          cancelComicDrag();
          _changed();
        }
      } finally {
        if (epoch == _epoch) {
          _dragSending = false;
          if (_dragPending != 0) comicDrag(0);
        }
      }
    });
  }

  Future<void> preview(CastPreviewGlitch value) async {
    _preview = value;
    if (!connected || content != null || _shownPreview == value.key) return;
    final epoch = _epoch + 1;
    await _finish();
    if (epoch != _epoch || !connected) return;
    _shownPreview = value.key;
    _contentId = 'preview-$epoch';
    final relay = CastRelayGlitch(MClient.defaultClient);
    _relay = relay;
    String? cover;
    try {
      final uri = Uri.tryParse(value.cover ?? '');
      if (uri != null &&
          ['http', 'https'].contains(uri.scheme) &&
          uri.host.isNotEmpty) {
        await relay.start(address: _transport.localAddress);
        cover = relay.remote(uri, value.headers).toString();
      }
      if (epoch != _epoch) return;
      await sendComicCommand({
        'type': 'PREVIEW',
        'title': value.title,
        'description': value.description,
        'cover': cover,
      });
    } catch (_) {
      if (epoch == _epoch) _shownPreview = null;
      rethrow;
    }
  }

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  Future<void> initialize() =>
      _ready ??= _initialize().catchError((Object error) {
        _ready = null;
        throw error;
      });

  Future<void> _initialize() async {
    if (!castSupportedGlitch) throw UnsupportedError('cast_platform');
    if (!RegExp(r'^[0-9A-Fa-f]{8}$').hasMatch(castApplicationIdGlitch)) {
      throw const FormatException('cast_app_id');
    }
    await _transport.initialize();
    _subscriptions.add(
      _transport.sessionChanges.listen((_) {
        volume = _transport.volume;
        debugPrint(
          '[GlitchCast] session connected=${_transport.connected} route=$videoRoute',
        );
        if (!_transport.connected) {
          unawaited(_finish());
        }
        _changed();
      }),
    );
    _subscriptions.add(
      _transport.devicesStream.listen(
        (value) {
          devices = value;
          _changed();
        },
        onError: (Object _) {
          error = 'connection';
          _changed();
        },
      ),
    );
    _subscriptions.add(_transport.messages.listen(receiveComicMessage));
    _subscriptions.add(
      _transport.mediaStatuses.listen((status) {
        if (content?.isComic != false || !_matches(status)) return;
        duration = status?.mediaInformation?.duration ?? duration;
        playing = status?.playerState == cast.CastMediaPlayerState.playing;
        if (status?.idleReason == cast.GoogleCastMediaIdleReason.error) {
          error = 'playback';
        } else if (playing && error == 'playback') {
          error = null;
        }
        if (_loaded &&
            status?.idleReason == cast.GoogleCastMediaIdleReason.finished &&
            duration > Duration.zero) {
          position = duration;
          content?.onProgress?.call(position, duration);
        }
        _changed();
      }),
    );
    _subscriptions.add(
      _transport.positions.listen((value) {
        if (!_loaded ||
            content?.isComic != false ||
            !_matches(_transport.mediaStatus)) {
          return;
        }
        final save = value.inSeconds ~/ 10 != position.inSeconds ~/ 10;
        position = value;
        if (save) content?.onProgress?.call(position, duration);
        _changed();
      }),
    );
  }

  bool _matches(cast.GoggleCastMediaStatus? status) =>
      (_contentId != null &&
          status?.mediaInformation?.contentId == _contentId) ||
      (_videoUrl != null && status?.mediaInformation?.contentUrl == _videoUrl);

  Future<void> discover() async {
    await initialize();
    await _transport.discover();
    devices = _transport.devices;
    _changed();
  }

  Future<void> stopDiscovery() async {
    if (_ready == null) return;
    try {
      await _transport.stopDiscovery();
    } catch (_) {}
  }

  Future<void> connect(cast.GoogleCastDevice device) async {
    await initialize();
    if (connected) await disconnect();
    await _transport.connect(device);
    _changed();
    if (_preview != null) await preview(_preview!);
  }

  Future<void> reloadComicUpscale() async {
    final current = content;
    if (current?.isComic != true) return;
    current!.page = page;
    final width = comicWidth;
    final fit = fitWidth;
    await load(current);
    await sendComicCommand({'type': 'FIT', 'fitWidth': fit});
    await setComicWidth(width);
  }

  Future<void> load(CastContentGlitch next) async {
    if (!connected) throw StateError('cast_disconnected');
    if (next.isComic && !castCustomReceiverGlitch) {
      throw StateError('cast_receiver_required');
    }
    final epoch = _epoch + 1;
    await _finish();
    if (epoch != _epoch || !connected) throw StateError('cast_cancelled');
    if (await _attach(next, epoch)) return;
    if (epoch != _epoch || !connected) throw StateError('cast_cancelled');
    _delegatedId = null;
    final relay = CastRelayGlitch(MClient.defaultClient);
    _relay = relay;
    final edge = _chapterEdge;
    _chapterEdge = null;
    if (next.isComic && edge != null && edge.$1 == next.mangaId) {
      next.page = edge.$2 < 0 ? next.pages.length - 1 : 0;
    }
    content = next;
    _comicHasPrevious = _comicHasNext = null;
    _contentId = 'glitch-${DateTime.now().microsecondsSinceEpoch}-$epoch';
    position = next.position;
    duration = Duration.zero;
    page = next.page;
    fitWidth = next.webtoon;
    comicWidth = 55;
    _changed();
    try {
      if (next.isComic) {
        if (next.pages.isEmpty) throw StateError('cast_no_pages');
        await relay.start(address: _transport.localAddress);
        if (epoch != _epoch) throw StateError('cast_cancelled');
        final upscale = CastUpscaleGlitch(comicUpscaleMode?.call() ?? 0);
        _upscale = upscale;
        final manifest = relay.json({
          'id': _contentId,
          'title': next.title,
          'rightToLeft': next.rightToLeft,
          'splitWidePages': next.splitWidePages,
          'splitRightFirst': next.splitRightFirst,
          'webtoon': next.webtoon,
          'pages': [
            for (final resolve in next.pages)
              relay
                  .file(() async => upscale.resolve(await resolve()))
                  .toString(),
          ],
        });
        _comicReady = Completer<void>();
        final ready = _comicReady!.future.timeout(const Duration(seconds: 30));
        unawaited(ready.then<void>((_) {}, onError: (Object _) {}));
        await sendComicCommand({
          'type': 'LOAD',
          'manifest': manifest.toString(),
          'page': page,
        });
        await ready;
      } else {
        final source = Uri.tryParse(next.video!);
        String type;
        Uri url;
        final session = await CastAssistantGlitch.session(
          source,
          next.headers,
          next.title,
        );
        if (epoch != _epoch) throw StateError('cast_cancelled');
        videoRoute = session == null ? 'device' : 'assistant';
        if (session != null) {
          url = session.url;
          type = session.type;
          _delegatedId = _contentId;
          _delegatedOrigin = castOriginGlitch(source);
        } else if (source?.scheme == 'http' || source?.scheme == 'https') {
          type = await relay.videoType(source!, next.headers);
          if (type == 'application/dash+xml') {
            if (next.headers.isNotEmpty) {
              throw UnsupportedError('cast_dash_headers');
            }
            url = source;
          } else {
            await relay.start(address: _transport.localAddress);
            url = relay.remote(source, next.headers);
          }
        } else {
          final file = source?.scheme == 'file'
              ? File.fromUri(source!)
              : File(next.video!);
          if (!await file.exists()) throw StateError('cast_file_missing');
          type = castMimeGlitch(file.path, video: true);
          if (type.contains('mpegurl') || type.contains('dash+xml')) {
            throw UnsupportedError('cast_local_playlist');
          }
          await relay.start(address: _transport.localAddress);
          url = relay.file(() async => file, contentType: type);
        }
        if (epoch != _epoch) throw StateError('cast_cancelled');
        _videoUrl = url;
        final ready = _transport.mediaStatuses
            .firstWhere(
              (status) =>
                  _matches(status) &&
                  (status?.playerState == cast.CastMediaPlayerState.playing ||
                      status?.playerState == cast.CastMediaPlayerState.paused),
            )
            .timeout(const Duration(seconds: 30));
        unawaited(ready.then<void>((_) {}, onError: (Object _) {}));
        await _transport.loadMedia(
          cast.GoogleCastMediaInformation(
            contentId: _contentId!,
            contentUrl: url,
            streamType: cast.CastMediaStreamType.buffered,
            contentType: type,
            metadata: cast.GoogleCastGenericMediaMetadata(title: next.title),
          ),
          position,
        );
        await ready;
      }
      if (epoch != _epoch) throw StateError('cast_cancelled');
      _loaded = true;
      CastForegroundGlitch.start(next.title, route: videoRoute);
      await next.onStarted?.call();
      if (epoch != _epoch) throw StateError('cast_cancelled');
      final wasEnabled = await WakelockPlus.enabled;
      if (epoch != _epoch) throw StateError('cast_cancelled');
      _releaseWakelock = !wasEnabled;
      await WakelockPlus.enable();
      _changed();
    } catch (_) {
      await relay.close();
      if (epoch == _epoch) {
        try {
          await _finish();
        } catch (_) {}
      }
      rethrow;
    }
  }

  Future<bool> _attach(CastContentGlitch next, int epoch) async {
    final id = _delegatedId;
    if (id == null ||
        next.video == null ||
        castOriginGlitch(Uri.tryParse(next.video!)) != _delegatedOrigin) {
      return false;
    }
    final status =
        _transport.mediaStatus ??
        await _transport.mediaStatuses.first.timeout(
          const Duration(seconds: 3),
          onTimeout: () => null,
        );
    final state = status?.playerState;
    if (epoch != _epoch ||
        status?.mediaInformation?.contentId != id ||
        (state != cast.CastMediaPlayerState.playing &&
            state != cast.CastMediaPlayerState.paused)) {
      return false;
    }
    content = next;
    _contentId = id;
    _videoUrl = status!.mediaInformation?.contentUrl;
    duration = status.mediaInformation?.duration ?? Duration.zero;
    position = _transport.position;
    playing = state == cast.CastMediaPlayerState.playing;
    videoRoute = 'assistant';
    _loaded = true;
    next.onProgress?.call(position, duration);
    CastForegroundGlitch.start(next.title, route: videoRoute);
    _releaseWakelock = !await WakelockPlus.enabled;
    await WakelockPlus.enable();
    _changed();
    return true;
  }

  void receiveComicMessage(String message) {
    if (message.length > 4096 || content?.isComic != true) return;
    try {
      final data = jsonDecode(message);
      if (data is! Map || data['v'] != 1 || data['id'] != _contentId) return;
      if (data['type'] == 'ERROR') {
        error = 'image';
        if (_comicReady?.isCompleted == false) {
          _comicReady!.completeError(StateError('cast_image'));
        }
      } else if (data['type'] == 'STATE' &&
          data['page'] is int &&
          data['loaded'] == true) {
        final index = data['page'] as int;
        if (index < 0 || index >= content!.pages.length) return;
        final changed = !_loaded || page != index;
        page = index;
        fitWidth = data['fitWidth'] == true;
        touchpadSupported = data['touchpad'] == true;
        _comicHasPrevious = data['hasPrevious'] is bool
            ? data['hasPrevious'] as bool
            : null;
        _comicHasNext = data['hasNext'] is bool
            ? data['hasNext'] as bool
            : null;
        final width = data['widthPercent'];
        if (width is num && width.isFinite) {
          comicWidth = width.toDouble().clamp(35, 100);
        }
        error = null;
        if (changed) content?.onPage?.call(page);
        if (_comicReady?.isCompleted == false) _comicReady!.complete();
      }
      _changed();
    } catch (_) {}
  }

  @visibleForTesting
  Future<void> sendComicCommand(Map<String, dynamic> message) async {
    await _transport.sendMessage(
      jsonEncode({'v': 1, 'id': _contentId, ...message}),
    );
  }

  Future<void> comicPage(int value) {
    cancelComicDrag();
    return sendComicCommand({
      'type': 'PAGE',
      'page': value.clamp(0, content!.pages.length - 1),
    });
  }

  Future<void> comicStep(int direction) async {
    cancelComicDrag();
    final chapter = direction < 0
        ? content?.previousChapter
        : content?.nextChapter;
    if (chapter != null && !(direction < 0 ? comicHasPrevious : comicHasNext)) {
      _chapterEdge = (content!.mangaId, direction);
      if (!await chapter()) _chapterEdge = null;
      return;
    }
    await (touchpadSupported
        ? sendComicCommand({'type': 'STEP', 'direction': direction})
        : comicPage(page + direction));
  }

  Future<void> comicFit() {
    cancelComicDrag();
    return sendComicCommand({'type': 'FIT', 'fitWidth': !fitWidth});
  }

  Future<void> setComicWidth(double width) {
    cancelComicDrag();
    return sendComicCommand({
      'type': 'WIDTH',
      'widthPercent': width.clamp(35, 100),
    });
  }

  Future<void> comicScroll(int direction) =>
      sendComicCommand({'type': 'SCROLL', 'direction': direction});
  Future<void> playPause() => playing ? _transport.pause() : _transport.play();
  Future<void> seek(Duration value) => _transport.seek(
    Duration(
      milliseconds: value.inMilliseconds.clamp(0, duration.inMilliseconds),
    ),
  );
  void setVolume(double value) {
    volume = value.clamp(0, 1);
    _transport.setVolume(volume);
    _changed();
  }

  Future<void> run(Future<void> Function() action) async {
    if (busy) return;
    busy = true;
    error = null;
    _changed();
    try {
      await action();
    } catch (failure) {
      final text = failure.toString();
      error = failure is DesktopCastConnectionErrorGlitch
          ? 'cast_${failure.stage}'
          : text.contains('cast_receiver_required')
          ? 'receiver'
          : text.contains('cast_image')
          ? 'image'
          : text.contains('cast_wifi_required')
          ? 'wifi'
          : text.contains('cast_dash_headers') ||
                text.contains('cast_local_playlist')
          ? 'format'
          : 'connection';
    } finally {
      busy = false;
      _changed();
    }
  }

  Future<void> _finish() async {
    final epoch = ++_epoch;
    _upscale?.close();
    _upscale = null;
    cancelComicDrag();
    _dragSending = false;
    touchpadSupported = false;
    _shownPreview = null;
    final old = content;
    final relay = _relay;
    content = null;
    _relay = null;
    _contentId = null;
    _videoUrl = null;
    final route = videoRoute;
    videoRoute = null;
    final loaded = _loaded;
    debugPrint('[GlitchCast] finish route=$route loaded=$loaded');
    _loaded = false;
    if (_comicReady?.isCompleted == false) {
      _comicReady!.completeError(StateError('cast_cancelled'));
    }
    _comicReady = null;
    if (loaded) {
      try {
        old?.onProgress?.call(position, duration);
        await old?.onStopped?.call(position);
      } catch (_) {}
    }
    await relay?.close();
    CastForegroundGlitch.stop(keepActivity: route == 'assistant');
    if (epoch == _epoch && _releaseWakelock) {
      _releaseWakelock = false;
      await WakelockPlus.disable();
    }
    _changed();
  }

  Future<void> disconnect() async {
    debugPrint('[GlitchCast] disconnect route=$videoRoute');
    _chapterEdge = null;
    _delegatedId = null;
    videoRoute = null;
    await _finish();
    if (_ready != null) {
      await _transport.disconnect();
    }
    _changed();
  }

  void stopOwner(String owner) {
    if (content?.owner == owner) {
      debugPrint('[GlitchCast] stopOwner route=$videoRoute');
      _delegatedId = null;
      videoRoute = null;
      content!.onStopped = null;
      final stop = content!.isComic
          ? sendComicCommand({'type': 'STOP'})
          : _transport.stop();
      final stopped = stop.catchError((Object _) {});
      final epoch = _epoch + 1;
      unawaited(
        _finish()
            .then((_) async {
              await stopped;
              if (epoch == _epoch && connected && _preview != null) {
                await preview(_preview!);
              }
            })
            .catchError((Object _) {}),
      );
    }
  }

  @override
  void dispose() {
    _disposed = true;
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
    unawaited(
      disconnect().whenComplete(_transport.dispose).catchError((Object _) {}),
    );
    super.dispose();
  }
}
