import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:ui';

import 'package:http/http.dart';
import 'package:mangayomi/services/wireguard/exit_route_glitch.dart';
import 'package:mangayomi/services/http/rhttp/src/model/settings.dart';

class GlitchCertificatePolicy {
  static const _name = 'mangayomi.glitch.ignoreCertificateErrors';
  static ReceivePort? _signal;

  static bool get ignoreErrors =>
      IsolateNameServer.lookupPortByName(_name) != null;

  static void configure(bool ignoreErrors) {
    if (ignoreErrors == GlitchCertificatePolicy.ignoreErrors) return;
    if (ignoreErrors) {
      final signal = ReceivePort()..listen((_) {});
      if (!IsolateNameServer.registerPortWithName(signal.sendPort, _name)) {
        signal.close();
        throw StateError('Could not apply certificate setting');
      }
      _signal = signal;
    } else {
      IsolateNameServer.removePortNameMapping(_name);
      _signal?.close();
      _signal = null;
    }
  }
}

class GlitchCertificateClient extends BaseClient {
  GlitchCertificateClient(this._create);

  final Client Function(bool ignoreErrors, int? exitPort) _create;
  final _clients = <(bool, int?), Client>{};
  bool _closed = false;

  @override
  Future<StreamedResponse> send(BaseRequest request) async {
    if (_closed) throw ClientException('Client is closed', request.url);
    final port = await ExitRouteGlitch.portFor(
      ExitRouteGlitch.take(request),
      request.url,
    );
    if (_closed) throw ClientException('Client is closed', request.url);
    final key = (GlitchCertificatePolicy.ignoreErrors, port);
    var client = _clients[key];
    if (client == null) {
      final stale = [
        for (final other in _clients.keys.toList().reversed)
          if (other.$2 != null && other.$2 != port) other,
      ];
      for (final other in stale.skip(3)) {
        _clients.remove(other)?.close();
      }
      client = _clients[key] = runZoned(
        () => _create(key.$1, port),
        zoneValues: {exitPortZoneGlitch: port},
      );
    }
    return client.send(request);
  }

  @override
  void close() {
    _closed = true;
    for (final client in _clients.values.toSet()) {
      client.close();
    }
    _clients.clear();
  }
}

HttpClient glitchConfigureCertificateValidation(
  HttpClient client,
  bool ignoreErrors,
) {
  if (ignoreErrors) client.badCertificateCallback = (_, _, _) => true;
  return client;
}

ClientSettings glitchApplyCertificatePolicy(
  ClientSettings settings,
  bool ignoreErrors,
) {
  if (!ignoreErrors || settings.tlsSettings?.verifyCertificates == false) {
    return settings;
  }
  final tls = settings.tlsSettings ?? const TlsSettings();
  return settings.copyWith(
    tlsSettings: TlsSettings(
      verifyCertificates: false,
      trustRootCertificates: tls.trustRootCertificates,
      trustedRootCertificates: tls.trustedRootCertificates,
      clientCertificate: tls.clientCertificate,
      minTlsVersion: tls.minTlsVersion,
      maxTlsVersion: tls.maxTlsVersion,
    ),
  );
}
