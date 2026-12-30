import 'dart:async';
import 'dart:io';
import 'dart:math';

class LoopbackServerGlitch {
  LoopbackServerGlitch(this.handle, {this.bind = HttpServer.bind});
  final void Function(HttpRequest) handle;
  final Future<HttpServer> Function(dynamic, int) bind;
  HttpServer? _server;
  Future<int>? _starting;
  int port = 0;
  final _random = Random.secure();
  String _token = '';
  final _rebound = StreamController<int>.broadcast(sync: true);
  Stream<int> get rebound => _rebound.stream;

  Future<int> ensure() =>
      _starting ??= _ensure().whenComplete(() => _starting = null);

  Future<bool> _alive() async {
    if (_server == null) return false;
    _token = List.generate(4, (_) => _random.nextInt(1 << 32)).join('-');
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 1);
    client.findProxy = (_) => 'DIRECT';
    try {
      final request = await client.getUrl(
        Uri.http('127.0.0.1:$port', '/glitch_health'),
      );
      request.followRedirects = false;
      final response = await request.close().timeout(
        const Duration(seconds: 1),
      );
      return response.statusCode == 204 &&
          response.headers.value('x-glitch-bridge') == _token;
    } catch (_) {
      return false;
    } finally {
      client.close(force: true);
    }
  }

  Future<int> _ensure() async {
    if (await _alive()) return port;
    final previous = _server;
    _server = null;
    await previous?.close(force: true);
    HttpServer server;
    try {
      server = await bind(InternetAddress.loopbackIPv4, port);
    } on SocketException {
      if (port == 0) rethrow;
      server = await bind(InternetAddress.loopbackIPv4, 0);
    }
    final recovering = port != 0;
    _server = server;
    port = server.port;
    server.listen(
      (request) {
        if (request.method == 'GET' && request.uri.path == '/glitch_health') {
          request.response.statusCode = HttpStatus.noContent;
          request.response.headers.set('x-glitch-bridge', _token);
          unawaited(request.response.close());
        } else {
          handle(request);
        }
      },
      onDone: () {
        if (identical(_server, server)) _server = null;
      },
      onError: (Object error) {
        if (identical(_server, server)) _server = null;
        unawaited(server.close(force: true));
      },
      cancelOnError: true,
    );
    if (recovering) _rebound.add(port);
    return port;
  }

  Future<void> close() async {
    try {
      await _starting;
    } catch (_) {}
    final server = _server;
    _server = null;
    await server?.close(force: true);
    port = 0;
  }
}
