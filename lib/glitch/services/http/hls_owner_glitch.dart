import 'dart:isolate';
import 'dart:ui';

import 'package:mangayomi/glitch/services/wireguard/exit_route_glitch.dart';
import 'package:mangayomi/services/http/hls_proxy.dart';

const _name = 'mangayomi.glitch.hlsOwner';
ReceivePort? _owned;

void ownHlsGlitch([bool own = true]) {
  if (_owned != null) IsolateNameServer.removePortNameMapping(_name);
  _owned?.close();
  _owned = null;
  if (!own) return;
  final port = _owned = ReceivePort();
  port.listen((message) async {
    final [reply as SendPort, call as String, ...args] = message as List;
    final proxy = HlsProxyService.instance;
    try {
      reply.send([
        switch (call) {
          'url' => await proxy.createUrl(
            args[0] as String,
            Map<String, String>.from(args[1] as Map),
          ),
          'input' => await proxy.registerPlaylistUrlGlitch(
            args[0] as String,
            args[1] as List,
            args[2] as Map,
            source: args[3] as int?,
          ),
          _ => await proxy.releasePlaylistUrlGlitch(args[0] as String),
        },
      ]);
    } catch (error) {
      reply.send([
        null,
        error is FormatException && error.source == null ? error.message : null,
      ]);
    }
  });
  IsolateNameServer.removePortNameMapping(_name);
  IsolateNameServer.registerPortWithName(port.sendPort, _name);
}

Future<T>? askHlsOwnerGlitch<T>(String call, List<Object?> args) {
  final owner = _owned == null
      ? IsolateNameServer.lookupPortByName(_name)
      : null;
  if (owner == null) return null;
  final reply = ReceivePort();
  owner.send([reply.sendPort, call, ...args]);
  return reply.first.then((answer) {
    final [value, ...error] = answer as List;
    if (error.isEmpty) return value as T;
    throw error.first == null
        ? StateError('HLS owner failed')
        : FormatException(error.first as String);
  });
}

Future<String>? ownedHlsUrlGlitch(String url, Map<String, String> headers) =>
    askHlsOwnerGlitch('url', [
      url,
      ExitRouteGlitch.stamp(headers, ExitRouteGlitch.current),
    ]);

Future<void> resumeHlsGlitch() async {
  try {
    await HlsProxyService.instance.resumeGlitch();
  } on Exception catch (_) {}
}
