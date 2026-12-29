import 'dart:ffi';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:mangayomi/glitch/utils/rust_library_glitch.dart';

final class _StatusNative extends Struct {
  @Int64()
  external int handshakeAgeMs;
  @Int64()
  external int packetAgeMs;
  @Uint64()
  external int rxBytes;
  @Uint64()
  external int txBytes;
  external Pointer<Utf8> error;
}

typedef _StartNative = Int64 Function(
  Pointer<Utf8>,
  Pointer<Uint16>,
  Pointer<Pointer<Utf8>>,
);
typedef _Start = int Function(
  Pointer<Utf8>,
  Pointer<Uint16>,
  Pointer<Pointer<Utf8>>,
);
typedef _StopNative = Int32 Function(Int64);
typedef _Stop = int Function(int);
typedef _StatusFunctionNative = Int32 Function(Int64, Pointer<_StatusNative>);
typedef _StatusFunction = int Function(int, Pointer<_StatusNative>);
typedef _FreeNative = Void Function(Pointer<Utf8>);
typedef _Free = void Function(Pointer<Utf8>);
typedef _RouteSetNative = Void Function(Pointer<Utf8>, Uint16);
typedef _RouteSet = void Function(Pointer<Utf8>, int);
typedef _RouteGetNative = Uint16 Function(Pointer<Utf8>);
typedef _RouteGet = int Function(Pointer<Utf8>);
typedef _SwitchStartNative = Uint16 Function();
typedef _SwitchStart = int Function();
typedef _SwitchSetNative = Void Function(Uint16);
typedef _SwitchSet = void Function(int);
typedef _PublicKeyNative = Int32 Function(Pointer<Uint8>, Pointer<Uint8>);
typedef _PublicKey = int Function(Pointer<Uint8>, Pointer<Uint8>);
typedef _Check = Pointer<Utf8> Function(Pointer<Utf8>);

typedef WireguardTunnelGlitch = ({int handle, int port});

class WireguardStatusGlitch {
  const WireguardStatusGlitch({
    this.handshakeAge,
    this.packetAge,
    this.rxBytes = 0,
    this.txBytes = 0,
    this.error,
  });

  final Duration? handshakeAge;
  final Duration? packetAge;
  final int rxBytes;
  final int txBytes;
  final String? error;

  bool get handshake => handshakeAge != null;
}

class WireguardExceptionGlitch implements Exception {
  const WireguardExceptionGlitch(this.message);

  final String message;

  @override
  String toString() => message;
}

class WireguardNativeGlitch {
  WireguardNativeGlitch(DynamicLibrary library)
    : _start = library.lookupFunction<_StartNative, _Start>(
        'glitch_wireguard_start',
      ),
      _stop = library.lookupFunction<_StopNative, _Stop>(
        'glitch_wireguard_stop',
      ),
      _status = library.lookupFunction<_StatusFunctionNative, _StatusFunction>(
        'glitch_wireguard_status',
      ),
      _free = library.lookupFunction<_FreeNative, _Free>(
        'glitch_wireguard_free',
      ),
      _routeSet = library.lookupFunction<_RouteSetNative, _RouteSet>(
        'glitch_wireguard_route_set',
      ),
      _routeGet = library.lookupFunction<_RouteGetNative, _RouteGet>(
        'glitch_wireguard_route_get',
      ),
      _switchStart = library.lookupFunction<_SwitchStartNative, _SwitchStart>(
        'glitch_wireguard_switch_start',
      ),
      _switchSet = library.lookupFunction<_SwitchSetNative, _SwitchSet>(
        'glitch_wireguard_switch_set',
      ),
      _publicKey = library.lookupFunction<_PublicKeyNative, _PublicKey>(
        'glitch_wireguard_public_key',
      ),
      _check = library.lookupFunction<_Check, _Check>('glitch_wireguard_check');

  static final instance = WireguardNativeGlitch(openRustLibraryGlitch());

  final _Start _start;
  final _Stop _stop;
  final _StatusFunction _status;
  final _Free _free;
  final _RouteSet _routeSet;
  final _RouteGet _routeGet;
  final _SwitchStart _switchStart;
  final _SwitchSet _switchSet;
  final _PublicKey _publicKey;
  final _Check _check;

  String? check(String config) {
    final text = config.toNativeUtf8();
    try {
      return _take(_check(text));
    } finally {
      calloc.free(text);
    }
  }

  void setRoute(String name, int? port) {
    final text = name.toNativeUtf8();
    try {
      _routeSet(text, port ?? 0);
    } finally {
      calloc.free(text);
    }
  }

  int? route(String name) {
    final text = name.toNativeUtf8();
    try {
      final port = _routeGet(text);
      return port == 0 ? null : port;
    } finally {
      calloc.free(text);
    }
  }

  int? startSwitch() {
    final port = _switchStart();
    return port == 0 ? null : port;
  }

  void setSwitch(int? upstream) => _switchSet(upstream ?? 0);

  Uint8List publicKey(Uint8List private) {
    if (private.length != 32) throw ArgumentError.value(private.length);
    final keys = calloc<Uint8>(64);
    try {
      keys.asTypedList(32).setAll(0, private);
      if (_publicKey(keys, keys + 32) == 0) {
        throw const WireguardExceptionGlitch('WireGuard key is invalid');
      }
      return Uint8List.fromList((keys + 32).asTypedList(32));
    } finally {
      calloc.free(keys);
    }
  }

  WireguardTunnelGlitch start(String config) {
    final text = config.toNativeUtf8();
    final port = calloc<Uint16>();
    final error = calloc<Pointer<Utf8>>();
    try {
      final handle = _start(text, port, error);
      if (handle != 0) return (handle: handle, port: port.value);
      throw WireguardExceptionGlitch(
        _take(error.value) ?? 'WireGuard tunnel failed to start',
      );
    } finally {
      calloc.free(text);
      calloc.free(port);
      calloc.free(error);
    }
  }

  bool stop(int handle) => _stop(handle) != 0;

  WireguardStatusGlitch? status(int handle) {
    final status = calloc<_StatusNative>();
    try {
      if (_status(handle, status) == 0) return null;
      final native = status.ref;
      Duration? age(int value) =>
          value < 0 ? null : Duration(milliseconds: value);
      return WireguardStatusGlitch(
        handshakeAge: age(native.handshakeAgeMs),
        packetAge: age(native.packetAgeMs),
        rxBytes: native.rxBytes,
        txBytes: native.txBytes,
        error: _take(native.error),
      );
    } finally {
      calloc.free(status);
    }
  }

  String? _take(Pointer<Utf8> text) {
    if (text == nullptr) return null;
    try {
      return text.toDartString();
    } finally {
      _free(text);
    }
  }
}

String? Function(String config) checkWireguardConfigGlitch = (config) =>
    WireguardNativeGlitch.instance.check(config);

Future<WireguardTunnelGlitch> startWireguardNativeGlitch(String config) =>
    Isolate.run(() => WireguardNativeGlitch.instance.start(config));

bool stopWireguardNativeGlitch(int handle) =>
    WireguardNativeGlitch.instance.stop(handle);

WireguardStatusGlitch? statusWireguardNativeGlitch(int handle) =>
    WireguardNativeGlitch.instance.status(handle);

class WireguardTunnelsGlitch {
  WireguardTunnelsGlitch({
    this.startNative = startWireguardNativeGlitch,
    this.stopNative = stopWireguardNativeGlitch,
    this.statusNative = statusWireguardNativeGlitch,
  });

  static final instance = WireguardTunnelsGlitch();

  final Future<WireguardTunnelGlitch> Function(String) startNative;
  final bool Function(int) stopNative;
  final WireguardStatusGlitch? Function(int) statusNative;
  final _open = <int>{};

  Future<WireguardTunnelGlitch> start(String config) async {
    final tunnel = await startNative(config);
    _open.add(tunnel.handle);
    return tunnel;
  }

  bool stop(int handle) => _open.remove(handle) && stopNative(handle);

  WireguardStatusGlitch? status(int handle) =>
      _open.contains(handle) ? statusNative(handle) : null;
}
