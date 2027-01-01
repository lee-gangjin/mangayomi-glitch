import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart' show AppLifecycleState;
import 'package:mangayomi/services/cast/cast_foreground_glitch.dart';
import 'package:mangayomi/services/upscale/remote_upscale_glitch.dart';
import 'package:mangayomi/services/wireguard/exit_assistant_glitch.dart';
import 'package:mangayomi/services/wireguard/exit_route_glitch.dart';
import 'package:mangayomi/services/wireguard/exit_store_glitch.dart';
import 'package:mangayomi/services/wireguard/wireguard_tunnel_glitch.dart';

typedef _RunningGlitch = ({int handle, int port, String stamp});

Future<String> exitConfigGlitch(String exit) async {
  if (exit == exitAssistantGlitch) return enrolAssistantExitGlitch();
  if (!exit.startsWith(exitNodePrefixGlitch)) {
    throw ExitUnavailableGlitch(exit, 'it is not a known exit');
  }
  await exitNodesFileGlitch.load();
  final node = exitNodesFileGlitch.current
      .where((node) => node.exit == exit)
      .firstOrNull;
  final config = node == null
      ? null
      : await ExitSecretsGlitch.read(ExitSecretsGlitch.node(node.id));
  if (config == null || config.trim().isEmpty) {
    throw ExitUnavailableGlitch(
      exit,
      'this exit node is not registered on this device',
    );
  }
  return config;
}

String exitStampGlitch(String exit) {
  if (exit != exitAssistantGlitch) return '';
  final config = RemoteUpscaleConfigStoreGlitch.current;
  return '${config.url.trim()}\n${config.token}';
}

void _setNativeRoute(String exit, int? port) {
  try {
    WireguardNativeGlitch.instance.setRoute(exit, port);
  } catch (_) {}
}

Future<bool> _answers(int port) async {
  try {
    final socket = await Socket.connect(
      InternetAddress.loopbackIPv4,
      port,
      timeout: const Duration(seconds: 1),
    );
    socket.destroy();
    return true;
  } on SocketException {
    return false;
  }
}

bool _backgroundWork() => ForegroundHoldGlitch.held;

class ExitTunnelsGlitch {
  ExitTunnelsGlitch({
    WireguardTunnelsGlitch? tunnels,
    this.config = exitConfigGlitch,
    this.stamp = exitStampGlitch,
    this.setRoute = _setNativeRoute,
    this.answers = _answers,
    this.backgroundWork = _backgroundWork,
    this.handshakeTimeout = const Duration(seconds: 8),
  }) : tunnels = tunnels ?? WireguardTunnelsGlitch.instance;

  static ExitTunnelsGlitch instance = ExitTunnelsGlitch();

  final WireguardTunnelsGlitch tunnels;
  final Future<String> Function(String exit) config;
  final String Function(String exit) stamp;
  final void Function(String exit, int? port) setRoute;
  final Future<bool> Function(int port) answers;
  final bool Function() backgroundWork;
  final Duration handshakeTimeout;
  final _running = <String, _RunningGlitch>{};
  final _starting = <String, Future<int>>{};
  bool _paused = false;
  Set<String> _suspended = const {};

  Set<String> get running => _running.keys.toSet();

  bool starting(String exit) => _starting.containsKey(exit);

  void stopStale() {
    for (final exit in running) {
      if (_running[exit]?.stamp != stamp(exit)) stop(exit);
    }
  }

  int? runningPort(String exit) {
    final tunnel = _running[exit];
    if (tunnel == null || tunnel.stamp != stamp(exit)) return null;
    final status = tunnels.status(tunnel.handle);
    return status == null || (status.error?.startsWith('udp ') ?? false)
        ? null
        : tunnel.port;
  }

  WireguardStatusGlitch? status(String exit) {
    final tunnel = _running[exit];
    return tunnel == null ? null : tunnels.status(tunnel.handle);
  }

  Future<int> portFor(String exit) {
    final port = runningPort(exit);
    if (port != null) return Future.value(port);
    return _starting[exit] ??= _start(exit).whenComplete(() {
      _starting.remove(exit);
    });
  }

  Future<int> _start(String exit) async {
    stop(exit);
    for (var attempt = 0; ; attempt++) {
      final text = await config(exit);
      final started = stamp(exit);
      final WireguardTunnelGlitch tunnel;
      try {
        tunnel = await tunnels.start(text);
      } on WireguardExceptionGlitch catch (error) {
        throw ExitUnavailableGlitch(exit, error.message);
      }
      if (await _handshake(tunnel.handle)) {
        _running[exit] = (
          handle: tunnel.handle,
          port: tunnel.port,
          stamp: started,
        );
        setRoute(exit, tunnel.port);
        return tunnel.port;
      }
      final reason = tunnels.status(tunnel.handle)?.error;
      tunnels.stop(tunnel.handle);
      if (exit != exitAssistantGlitch || attempt > 0) {
        throw ExitUnavailableGlitch(
          exit,
          reason ?? 'the exit node did not answer the handshake',
        );
      }
    }
  }

  Future<bool> _handshake(int handle) async {
    final deadline = DateTime.now().add(handshakeTimeout);
    while (true) {
      final status = tunnels.status(handle);
      if (status == null) return false;
      if (status.handshake) return true;
      if (!DateTime.now().isBefore(deadline)) return false;
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
  }

  void stop(String exit) {
    final tunnel = _running.remove(exit);
    if (tunnel == null) return;
    setRoute(exit, null);
    tunnels.stop(tunnel.handle);
  }

  void retain(Set<String> exits) {
    for (final exit in running) {
      if (!exits.contains(exit)) stop(exit);
    }
  }

  Future<void> onLifecycleState(AppLifecycleState state) async {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      _paused = true;
      if (!backgroundWork()) {
        _suspended = {..._suspended, ...running};
        retain(const {});
      }
    } else if (state == AppLifecycleState.resumed && _paused) {
      _paused = false;
      final suspended = _suspended;
      _suspended = const {};
      for (final exit in running) {
        final tunnel = _running[exit];
        if (tunnel == null) continue;
        final status = tunnels.status(tunnel.handle);
        if (status == null ||
            status.error != null ||
            !await answers(tunnel.port)) {
          if (_running[exit] == tunnel) stop(exit);
        }
      }
      await Future.wait([
        for (final exit in suspended)
          portFor(exit).then<void>((_) {}, onError: (Object _) {}),
      ]);
    }
  }
}
