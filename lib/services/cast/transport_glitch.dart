import 'dart:async';
import 'dart:io';

import 'package:flutter_chrome_cast/flutter_chrome_cast.dart' as cast;

const castNamespaceGlitch = 'urn:x-cast:com.mangayomi.glitch.reader';
const castApplicationIdGlitch = '0A223E0D';
const castCustomReceiverGlitch = castApplicationIdGlitch != 'CC1AD845';

class CastTransportGlitch {
  bool get connected =>
      cast.GoogleCastSessionManager.instance.hasConnectedSession;
  cast.GoogleCastDevice? get device =>
      cast.GoogleCastSessionManager.instance.currentSession?.device;
  double get volume =>
      cast
          .GoogleCastSessionManager
          .instance
          .currentSession
          ?.currentDeviceVolume ??
      1;
  List<cast.GoogleCastDevice> get devices =>
      cast.GoogleCastDiscoveryManager.instance.devices;
  Stream<void> get sessionChanges =>
      cast.GoogleCastSessionManager.instance.currentSessionStream.map((_) {});
  Stream<List<cast.GoogleCastDevice>> get devicesStream =>
      cast.GoogleCastDiscoveryManager.instance.devicesStream;
  Stream<String> get messages => cast
      .GoogleCastSessionManager
      .instance
      .messageStream
      .where((message) => message.namespace == castNamespaceGlitch)
      .map((message) => message.message);
  cast.GoggleCastMediaStatus? get mediaStatus =>
      cast.GoogleCastRemoteMediaClient.instance.mediaStatus;
  Stream<cast.GoggleCastMediaStatus?> get mediaStatuses =>
      cast.GoogleCastRemoteMediaClient.instance.mediaStatusStream;
  Stream<Duration> get positions =>
      cast.GoogleCastRemoteMediaClient.instance.playerPositionStream;
  Duration get position {
    try {
      return cast.GoogleCastRemoteMediaClient.instance.playerPosition;
    } catch (_) {
      return Duration.zero;
    }
  }

  InternetAddress? get localAddress => null;

  Future<void> initialize() async {
    cast.GoogleCastLogger.level = cast.CastLogLevel.none;
    final options = Platform.isAndroid
        ? cast.GoogleCastOptionsAndroid(
            appId: castApplicationIdGlitch,
            stopCastingOnAppTerminated: false,
          )
        : cast.IOSGoogleCastOptions(
            cast.GoogleCastDiscoveryCriteriaInitialize.initWithApplicationID(
              castApplicationIdGlitch,
            ),
            disableDiscoveryAutostart: true,
            disableAnalyticsLogging: true,
            stopCastingOnAppTerminated: false,
            stopReceiverApplicationWhenEndingSession: false,
            suspendSessionsWhenBackgrounded: false,
          );
    if (!await cast.GoogleCastContext.instance.setSharedInstanceWithOptions(
      options,
    )) {
      throw StateError('cast_initialize');
    }
    if (castCustomReceiverGlitch) {
      await cast.GoogleCastSessionManager.instance.addMessageChannel(
        castNamespaceGlitch,
      );
    }
  }

  Future<void> discover() =>
      cast.GoogleCastDiscoveryManager.instance.startDiscovery(activeScan: true);
  Future<void> stopDiscovery() =>
      cast.GoogleCastDiscoveryManager.instance.stopDiscovery();

  Future<void> connect(cast.GoogleCastDevice device) async {
    final session = cast.GoogleCastSessionManager.instance;
    final done = session.currentSessionStream
        .firstWhere(
          (value) =>
              value?.connectionState == cast.GoogleCastConnectState.connected &&
              value?.device?.deviceID == device.deviceID,
        )
        .timeout(const Duration(seconds: 20));
    unawaited(done.then<void>((_) {}, onError: (Object _) {}));
    if (!await session.startSessionWithDevice(device)) {
      throw StateError('cast_connect');
    }
    await done;
  }

  Future<void> sendMessage(String message) async {
    if (!await cast.GoogleCastSessionManager.instance.sendMessage(
      castNamespaceGlitch,
      message,
    )) {
      throw StateError('cast_send');
    }
  }

  Future<void> loadMedia(
    cast.GoogleCastMediaInformation media,
    Duration position,
  ) => cast.GoogleCastRemoteMediaClient.instance.loadMedia(
    media,
    playPosition: position,
  );
  Future<void> play() => cast.GoogleCastRemoteMediaClient.instance.play();
  Future<void> pause() => cast.GoogleCastRemoteMediaClient.instance.pause();
  Future<void> stop() => cast.GoogleCastRemoteMediaClient.instance.stop();
  Future<void> seek(Duration position) =>
      cast.GoogleCastRemoteMediaClient.instance.seek(
        cast.GoogleCastMediaSeekOption(
          position: position,
          resumeState: cast.GoogleCastMediaResumeState.unchanged,
        ),
      );
  void setVolume(double value) =>
      cast.GoogleCastSessionManager.instance.setDeviceVolume(value);
  Future<void> disconnect() async {
    await cast.GoogleCastSessionManager.instance.endSessionAndStopCasting();
  }

  Future<void> dispose() async {}
}
