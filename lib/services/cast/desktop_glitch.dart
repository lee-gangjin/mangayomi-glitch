import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:bonsoir/bonsoir.dart';
import 'package:flutter_chrome_cast/flutter_chrome_cast.dart' as cast;
import 'package:mangayomi/services/cast/channel_glitch.dart';
import 'package:mangayomi/services/cast/transport_glitch.dart';
import 'package:mangayomi/services/cast/relay_glitch.dart';

const _connection = 'urn:x-cast:com.google.cast.tp.connection';
const _heartbeat = 'urn:x-cast:com.google.cast.tp.heartbeat';
const _receiver = 'urn:x-cast:com.google.cast.receiver';
const _media = 'urn:x-cast:com.google.cast.media';

class DesktopCastConnectionErrorGlitch extends StateError {
  DesktopCastConnectionErrorGlitch(this.stage, Object cause)
    : super('cast_$stage: $cause');
  final String stage;
}

class DesktopCastDeviceGlitch extends cast.GoogleCastDevice {
  DesktopCastDeviceGlitch({
    required super.deviceID,
    required super.friendlyName,
    required this.addresses,
    required this.port,
    super.modelName,
  }) : super(
         uniqueID: deviceID,
         statusText: null,
         deviceVersion: '',
         isOnLocalNetwork: true,
         category: 'cast',
       );
  final List<InternetAddress> addresses;
  final int port;

  static DesktopCastDeviceGlitch? fromService(BonsoirService service) {
    final addresses =
        service.hostAddresses
            .map(InternetAddress.tryParse)
            .whereType<InternetAddress>()
            .where(
              (address) =>
                  !address.isMulticast &&
                  !address.isLinkLocal &&
                  !address.isLoopback,
            )
            .toList()
          ..sort(
            (a, b) => (a.type == InternetAddressType.IPv4 ? 0 : 1).compareTo(
              b.type == InternetAddressType.IPv4 ? 0 : 1,
            ),
          );
    if (addresses.isEmpty || service.port < 1 || service.port > 65535) {
      return null;
    }
    final capabilities = int.tryParse(service.attributes['ca'] ?? '');
    if (capabilities != null && capabilities & 1 == 0) return null;
    return DesktopCastDeviceGlitch(
      deviceID: service.attributes['id'] ?? service.name,
      friendlyName: service.attributes['fn'] ?? service.name,
      modelName: service.attributes['md'],
      addresses: addresses,
      port: service.port,
    );
  }
}

class DesktopCastTransportGlitch extends CastTransportGlitch {
  DesktopCastTransportGlitch({this.resolveLocalAddress});
  final Future<InternetAddress> Function(InternetAddress peer)?
  resolveLocalAddress;
  InternetAddress? _localAddress;
  BonsoirDiscovery? _discovery;
  StreamSubscription<BonsoirDiscoveryEvent>? _discoverySubscription;
  final _found = <String, DesktopCastDeviceGlitch>{};
  final _sessions = StreamController<void>.broadcast();
  final _devices = StreamController<List<cast.GoogleCastDevice>>.broadcast();
  final _messages = StreamController<String>.broadcast();
  final _statuses = StreamController<cast.GoggleCastMediaStatus?>.broadcast();
  final _positions = StreamController<Duration>.broadcast();
  SecureSocket? _socket;
  StreamSubscription<CastPacketGlitch>? _incoming;
  Timer? _timer;
  final _requests = <int, (String, Completer<Map<String, dynamic>>)>{};
  int _requestId = 0;
  int _epoch = 0;
  bool _disposed = false;
  String? _transportId, _sessionId;
  final _sender = 'sender-${DateTime.now().microsecondsSinceEpoch}';
  DesktopCastDeviceGlitch? _device;
  double _volume = 1;
  DateTime _lastReceived = DateTime.now();
  Map<String, dynamic> _mediaState = {};
  cast.GoggleCastMediaStatus? _status;
  Duration _position = Duration.zero;

  @override
  bool get connected => _transportId != null && _socket != null;
  @override
  cast.GoogleCastDevice? get device => _device;
  @override
  double get volume => _volume;
  @override
  InternetAddress? get localAddress => _localAddress;
  @override
  List<cast.GoogleCastDevice> get devices =>
      _found.values.toList()
        ..sort((a, b) => a.friendlyName.compareTo(b.friendlyName));
  @override
  Stream<void> get sessionChanges => _sessions.stream;
  @override
  Stream<List<cast.GoogleCastDevice>> get devicesStream => _devices.stream;
  @override
  Stream<String> get messages => _messages.stream;
  @override
  cast.GoggleCastMediaStatus? get mediaStatus => _status;
  @override
  Stream<cast.GoggleCastMediaStatus?> get mediaStatuses => _statuses.stream;
  @override
  Stream<Duration> get positions => _positions.stream;
  @override
  Duration get position => _position;
  @override
  Future<void> initialize() async {}

  @override
  Future<void> discover() async {
    await stopDiscovery();
    if (_disposed) return;
    final discovery = BonsoirDiscovery(
      type: '_googlecast._tcp',
      printLogs: false,
    );
    _discovery = discovery;
    _found.clear();
    _devices.add(devices);
    try {
      await discovery.initialize();
      if (_discovery != discovery) {
        await discovery.stop();
        return;
      }
      _discoverySubscription = discovery.eventStream!.listen(
        (event) {
          if (_discovery != discovery) return;
          if (event is BonsoirDiscoveryServiceFoundEvent) {
            event.service.resolve(discovery.serviceResolver);
          } else if (event is BonsoirDiscoveryServiceResolvedEvent ||
              event is BonsoirDiscoveryServiceUpdatedEvent) {
            final service = event.service;
            if (service == null) return;
            final device = DesktopCastDeviceGlitch.fromService(service);
            if (device != null) _found[service.name] = device;
            _devices.add(devices);
          } else if (event is BonsoirDiscoveryServiceLostEvent) {
            _found.remove(event.service.name);
            _devices.add(devices);
          }
        },
        onError: (Object error) {
          if (_discovery == discovery) _devices.addError(error);
        },
      );
      await discovery.start();
    } catch (_) {
      if (_discovery == discovery) await stopDiscovery();
      rethrow;
    }
  }

  @override
  Future<void> stopDiscovery() async {
    final discovery = _discovery;
    _discovery = null;
    await _discoverySubscription?.cancel();
    _discoverySubscription = null;
    if (discovery?.isReady == true && discovery?.isStopped == false) {
      await discovery!.stop();
    }
  }

  @override
  Future<void> connect(cast.GoogleCastDevice device) async {
    if (device is! DesktopCastDeviceGlitch || _disposed) {
      throw StateError('cast_device');
    }
    await disconnect();
    final epoch = _epoch;
    var stage = 'network';
    try {
      SecureSocket? socket;
      for (final address in device.addresses) {
        try {
          socket = await SecureSocket.connect(
            address,
            device.port,
            onBadCertificate: (_) => true,
            timeout: const Duration(seconds: 5),
          );
          break;
        } on SocketException {
          if (epoch != _epoch || address == device.addresses.last) rethrow;
        }
      }
      if (epoch != _epoch || _disposed || socket == null) {
        socket?.destroy();
        throw StateError('cast_cancelled');
      }
      _socket = socket;
      unawaited(
        socket.done.then<void>(
          (_) {},
          onError: (Object error) {
            if (epoch == _epoch) _close(error);
          },
        ),
      );
      _device = device;
      _lastReceived = DateTime.now();
      _incoming = CastPacketGlitch.decode(socket).listen(
        (packet) {
          if (epoch == _epoch) _receive(packet);
        },
        onError: (Object error) {
          if (epoch == _epoch) _close(error);
        },
        onDone: () {
          if (epoch == _epoch) _close(StateError('cast_disconnected'));
        },
      );
      var ticks = 0;
      _timer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (DateTime.now().difference(_lastReceived) >
            const Duration(seconds: 15)) {
          _close(TimeoutException('cast_heartbeat'));
          return;
        }
        try {
          if (++ticks % 5 == 0) {
            _send(_heartbeat, {'type': 'PING'}, destination: 'receiver-0');
            _send(_receiver, {'type': 'GET_STATUS'});
          }
          if (_status != null &&
              _status!.playerState != cast.CastMediaPlayerState.idle) {
            _send(_media, {
              'type': 'GET_STATUS',
              'mediaSessionId': _status!.mediaSessionID,
            });
          }
        } catch (error) {
          _close(error);
        }
      });
      stage = 'relay';
      _localAddress =
          await (resolveLocalAddress?.call(socket.remoteAddress) ??
              CastRelayGlitch.lanAddress(peer: socket.remoteAddress));
      if (epoch != _epoch || _disposed) throw StateError('cast_cancelled');
      stage = 'status';
      _connectChannel('receiver-0');
      var response = await _request(_receiver, {'type': 'GET_STATUS'});
      Map? app = _application(response);
      if (app == null) {
        stage = 'launch';
        response = await _request(_receiver, {
          'type': 'LAUNCH',
          'appId': castApplicationIdGlitch,
        });
        app = _application(response);
      }
      if (app?['transportId'] is! String || app?['sessionId'] is! String) {
        throw StateError('cast_launch');
      }
      _transportId = app!['transportId'] as String;
      _sessionId = app['sessionId'] as String;
      _connectChannel(_transportId!);
      _send(_media, {'type': 'GET_STATUS'});
      _sessions.add(null);
    } catch (error) {
      if (epoch == _epoch) _close(error);
      throw DesktopCastConnectionErrorGlitch(
        error is HandshakeException ? 'tls' : stage,
        error,
      );
    }
  }

  void _connectChannel(String destination) {
    _send(_connection, {
      'type': 'CONNECT',
      'origin': <String, dynamic>{},
      'connType': 0,
      'userAgent': 'Mangayomi Glitch (${Platform.operatingSystem})',
    }, destination: destination);
  }

  Map? _application(Map response) {
    final status = response['status'];
    final apps = status is Map ? status['applications'] : null;
    return apps is List
        ? apps
              .whereType<Map>()
              .where((app) => app['appId'] == castApplicationIdGlitch)
              .firstOrNull
        : null;
  }

  void _send(
    String namespace,
    Map<String, dynamic> data, {
    String? destination,
  }) {
    final socket = _socket;
    if (socket == null) throw StateError('cast_disconnected');
    socket.add(
      CastPacketGlitch(
        namespace == _heartbeat ? 'sender-0' : _sender,
        destination ??
            (namespace == _receiver
                ? 'receiver-0'
                : _transportId ?? 'receiver-0'),
        namespace,
        jsonEncode({'requestId': ++_requestId, ...data}),
      ).encode(),
    );
  }

  Future<Map<String, dynamic>> _request(
    String namespace,
    Map<String, dynamic> data,
  ) async {
    final id = _requestId + 1;
    final result = Completer<Map<String, dynamic>>();
    _requests[id] = (namespace, result);
    try {
      _send(namespace, {...data, 'requestId': id});
      return await result.future.timeout(const Duration(seconds: 20));
    } finally {
      _requests.remove(id);
    }
  }

  void _receive(CastPacketGlitch packet) {
    final platformHeartbeat =
        packet.namespace == _heartbeat &&
        packet.source == 'receiver-0' &&
        packet.destination == 'sender-0';
    if (packet.destination != _sender &&
        packet.destination != '*' &&
        !platformHeartbeat) {
      return;
    }
    if (packet.source != 'receiver-0' && packet.source != _transportId) return;
    try {
      final decoded = jsonDecode(packet.payload);
      if (decoded is! Map<String, dynamic>) return;
      _lastReceived = DateTime.now();
      final type = decoded['type'];
      if (packet.namespace == _heartbeat && type == 'PING') {
        _send(_heartbeat, {'type': 'PONG'}, destination: packet.source);
      } else if (packet.namespace == _connection && type == 'CLOSE') {
        _close(StateError('cast_disconnected'));
        return;
      } else if (packet.namespace == _receiver && type == 'RECEIVER_STATUS') {
        final state = decoded['status'];
        final level = state is Map && state['volume'] is Map
            ? state['volume']['level']
            : null;
        if (level is num && level.isFinite) {
          _volume = level.toDouble().clamp(0, 1);
        }
        if (connected) {
          if (state is Map &&
              state.containsKey('applications') &&
              _application(decoded)?['transportId'] != _transportId) {
            _close(StateError('cast_receiver_changed'));
            return;
          }
          _sessions.add(null);
        }
      } else if (packet.source == _transportId &&
          packet.namespace == castNamespaceGlitch) {
        _messages.add(packet.payload);
      } else if (packet.source == _transportId &&
          packet.namespace == _media &&
          type == 'MEDIA_STATUS') {
        _updateMedia(decoded);
      }
      final requestId = decoded['requestId'];
      final pending = _requests[requestId];
      if (pending != null && pending.$1 == packet.namespace) {
        _requests.remove(requestId);
        if ([
          'INVALID_REQUEST',
          'INVALID_PLAYER_STATE',
          'LAUNCH_ERROR',
          'LOAD_FAILED',
          'LOAD_CANCELLED',
        ].contains(type)) {
          pending.$2.completeError(StateError('cast_$type'));
        } else {
          pending.$2.complete(decoded);
        }
      }
    } catch (error) {
      _close(error);
    }
  }

  void _updateMedia(Map<String, dynamic> data) {
    final statuses = data['status'];
    if (statuses is! List) throw const FormatException('cast_media_status');
    if (statuses.isEmpty) {
      _mediaState = {};
      _status = null;
      _statuses.add(null);
      return;
    }
    final next = Map<String, dynamic>.from(statuses.first as Map);
    if (next['mediaSessionId'] != _mediaState['mediaSessionId']) {
      _mediaState = {};
    }
    final previousMedia = _mediaState['media'];
    _mediaState.addAll(next);
    if (previousMedia is Map && next['media'] is Map) {
      _mediaState['media'] = {...previousMedia, ...next['media'] as Map};
    }
    final media = _mediaState['media'];
    final id = _mediaState['mediaSessionId'];
    if (id is! int) throw const FormatException('cast_media_session');
    final player = _mediaState['playerState'];
    _status = cast.GoggleCastMediaStatus(
      mediaSessionID: id,
      playerState:
          cast.CastMediaPlayerState.values
              .where((state) => state.name.toUpperCase() == player)
              .firstOrNull ??
          cast.CastMediaPlayerState.unknown,
      idleReason: cast.GoogleCastMediaIdleReason.values
          .where(
            (state) => state.name.toUpperCase() == _mediaState['idleReason'],
          )
          .firstOrNull,
      playbackRate: _mediaState['playbackRate'] is num
          ? _mediaState['playbackRate'] as num
          : 1,
      volume: _volume,
      isMuted: false,
      repeatMode: cast.GoogleCastMediaRepeatMode.off,
      mediaInformation: media is Map && media['contentId'] is String
          ? cast.GoogleCastMediaInformation(
              contentId: media['contentId'] as String,
              contentUrl: media['contentUrl'] is String
                  ? Uri.tryParse(media['contentUrl'] as String)
                  : null,
              contentType: media['contentType'] as String? ?? '',
              streamType: cast.CastMediaStreamType.buffered,
              duration: _seconds(media['duration']),
            )
          : null,
    );
    _statuses.add(_status);
    final position = _seconds(_mediaState['currentTime']);
    if (position != null) _positions.add(_position = position);
  }

  Duration? _seconds(Object? value) =>
      value is num && value.isFinite && value >= 0 && value < 1e10
      ? Duration(milliseconds: (value * 1000).round())
      : null;

  @override
  Future<void> sendMessage(String message) async {
    if (!connected) throw StateError('cast_disconnected');
    _send(castNamespaceGlitch, jsonDecode(message) as Map<String, dynamic>);
  }

  @override
  Future<void> loadMedia(
    cast.GoogleCastMediaInformation media,
    Duration position,
  ) async {
    await _request(_media, {
      'type': 'LOAD',
      'autoplay': true,
      'currentTime': position.inMilliseconds / 1000,
      'media': {
        'contentId': media.contentId,
        if (media.contentUrl != null) 'contentUrl': media.contentUrl.toString(),
        'contentType': media.contentType,
        'streamType': 'BUFFERED',
        if (media.metadata != null) 'metadata': media.metadata!.toMap(),
      },
    });
  }

  Future<void> _mediaCommand(
    String type, [
    Map<String, dynamic> fields = const {},
  ]) async {
    if (_status == null) throw StateError('cast_media_missing');
    await _request(_media, {
      'type': type,
      'mediaSessionId': _status!.mediaSessionID,
      ...fields,
    });
  }

  @override
  Future<void> play() => _mediaCommand('PLAY');
  @override
  Future<void> pause() => _mediaCommand('PAUSE');
  @override
  Future<void> stop() async {
    if (_status != null) await _mediaCommand('STOP');
  }

  @override
  Future<void> seek(Duration position) =>
      _mediaCommand('SEEK', {'currentTime': position.inMilliseconds / 1000});
  @override
  void setVolume(double value) {
    _send(_receiver, {
      'type': 'SET_VOLUME',
      'volume': {'level': value.clamp(0, 1)},
    });
  }

  void _close(Object reason) {
    ++_epoch;
    _timer?.cancel();
    _timer = null;
    unawaited(_incoming?.cancel().catchError((Object _) {}));
    _incoming = null;
    _socket?.destroy();
    _socket = null;
    _localAddress = null;
    _transportId = _sessionId = null;
    _device = null;
    _status = null;
    _mediaState = {};
    for (final request in _requests.values) {
      request.$2.completeError(reason);
    }
    _requests.clear();
    if (!_disposed) {
      _statuses.add(null);
      _sessions.add(null);
    }
  }

  @override
  Future<void> disconnect() async {
    if (connected) {
      try {
        _send(_receiver, {'type': 'STOP', 'sessionId': _sessionId});
        await _socket!.flush().timeout(const Duration(seconds: 2));
      } catch (_) {}
    }
    _close(StateError('cast_disconnected'));
  }

  @override
  Future<void> dispose() async {
    _disposed = true;
    _close(StateError('cast_disposed'));
    await stopDiscovery();
    await Future.wait([
      _sessions.close(),
      _devices.close(),
      _messages.close(),
      _statuses.close(),
      _positions.close(),
    ]);
  }
}
