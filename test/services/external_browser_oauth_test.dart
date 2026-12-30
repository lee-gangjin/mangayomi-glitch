import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/services/external_browser.dart';

Future<int> _pickFreePort() async {
  final socket = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  final port = socket.port;
  await socket.close();
  return port;
}

void main() {
  test('loopback OAuth ignores favicon and returns callback code', () async {
    final port = await _pickFreePort();

    final result = await ExternalBrowser.openOAuthLoopbackForTest(
      'https://example.com/oauth/authorize',
      port: port,
      openUrl: (_) async {
        final client = HttpClient();
        try {
          final favReq = await client.getUrl(
            Uri.parse('http://localhost:$port/favicon.ico'),
          );
          final favRes = await favReq.close();
          await favRes.drain<void>();
          expect(favRes.statusCode, HttpStatus.noContent);

          final cbReq = await client.getUrl(
            Uri.parse('http://127.0.0.1:$port/success?code=abc123&state=xyz'),
          );
          final cbRes = await cbReq.close();
          await cbRes.drain<void>();
          expect(cbRes.statusCode, HttpStatus.ok);
        } finally {
          client.close(force: true);
        }
        return true;
      },
    );

    expect(result?.queryParameters['code'], 'abc123');
    expect(result?.queryParameters['state'], 'xyz');
  });
}
