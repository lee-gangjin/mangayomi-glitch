import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/services/http/m_client.dart';

class _LocalClient extends HttpOverrides {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'the shared webview server ignores unknown routes and restarts',
    () async {
      addTearDown(stopWebviewServerGlitch);
      await ensureWebviewServerGlitch();
      final client = _LocalClient().createHttpClient(null);
      addTearDown(() => client.close(force: true));
      final req = await client.getUrl(
        Uri.parse('http://127.0.0.1:$cfPort/unknown'),
      );
      final response = await req.close();
      expect(response.statusCode, 404);
      await response.drain<void>();
      await stopWebviewServerGlitch();
      expect(cfPort, 0);
      await ensureWebviewServerGlitch();
      expect(cfPort, greaterThan(0));
    },
  );
}
