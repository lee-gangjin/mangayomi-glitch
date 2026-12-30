import 'dart:async';
import 'dart:io';

import 'package:http/http.dart';
import 'package:http/io_client.dart';
import 'package:mangayomi/glitch/services/http/certificate_policy_glitch.dart';
import 'package:mangayomi/glitch/services/http/sni_fragment_glitch.dart';

class ExtensionClientGlitch extends BaseClient {
  final _direct = _client(false);
  final _sni = _client(true);

  static GlitchCertificateClient _client(bool sni) =>
      GlitchCertificateClient((ignore, exit) {
        final io = HttpClient()..idleTimeout = const Duration(minutes: 2);
        if (exit != null) {
          io.findProxy = exitFindProxyGlitch(exit);
        } else if (sni) {
          io.findProxy = (uri) {
            if (uri.scheme != 'http' && uri.scheme != 'https') {
              throw ArgumentError('Unsupported HTTP scheme');
            }
            return 'DIRECT';
          };
          io.connectionFactory = (uri, _, _) => _connect(uri, ignore);
        } else {
          io.findProxy = null;
        }
        return IOClient(glitchConfigureCertificateValidation(io, ignore));
      });

  @override
  Future<StreamedResponse> send(BaseRequest request) =>
      (GlitchSniProxy.managedForRequest ? _sni : _direct).send(request);

  @override
  void close() {
    _direct.close();
    _sni.close();
  }
}

Future<ConnectionTask<Socket>> _connect(Uri uri, bool ignore) async {
  if (uri.scheme == 'http') return Socket.startConnect(uri.host, uri.port);
  if (uri.host == '127.0.0.1' || uri.host == 'localhost') {
    return SecureSocket.startConnect(
      uri.host,
      uri.port,
      onBadCertificate: (_) => ignore && GlitchCertificatePolicy.ignoreErrors,
    );
  }
  final task = await Socket.startConnect(
    InternetAddress.loopbackIPv4,
    glitchSniProxyPort,
  );
  return ConnectionTask.fromSocket(
    task.socket.then((socket) async {
      try {
        await openSniTunnelGlitch(
          socket,
          uri,
        ).timeout(const Duration(seconds: 20));
        return await SecureSocket.secure(
          socket,
          host: uri.host,
          onBadCertificate: (_) =>
              ignore && GlitchCertificatePolicy.ignoreErrors,
        );
      } catch (_) {
        socket.destroy();
        rethrow;
      }
    }),
    task.cancel,
  );
}
