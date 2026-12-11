import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/glitch/services/live_sync/account_glitch.dart';
import 'package:mangayomi/services/secure_storage.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('glitch/secure_storage');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  setUp(() => debugDefaultTargetPlatformOverride = TargetPlatform.macOS);
  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    messenger.setMockMethodCallHandler(channel, null);
  });

  test('LiveSync and the common storage share the macOS bundle', () async {
    String? saved;
    messenger.setMockMethodCallHandler(channel, (call) async {
      final args = call.arguments as Map;
      expect(args['key'], 'glitch_live_sync_v1');
      if (call.method == 'write') saved = args['value'] as String?;
      return call.method == 'read' ? saved : null;
    });
    final store = LiveSyncStoreGlitch();
    expect(await store.read(), isNull);
    await store.write('session');
    expect(await secureStorage.read(key: 'glitch_live_sync_v1'), 'session');
    expect(await LiveSyncStoreGlitch().read(), 'session');
    await secureStorage.delete(key: 'glitch_live_sync_v1');
    expect(await store.read(), isNull);
  });

  test('locked or denied keychains remain errors', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'read');
      throw PlatformException(code: 'secure_storage', details: -25308);
    });
    await expectLater(
      LiveSyncStoreGlitch().read(),
      throwsA(isA<PlatformException>()),
    );
  });
}
