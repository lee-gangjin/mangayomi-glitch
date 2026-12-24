import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/glitch/providers/novel_translation_queue_glitch.dart';
import 'package:mangayomi/modules/more/settings/downloads/providers/downloads_state_provider.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/glitch/services/download_engine/android_service_glitch.dart';
import 'package:mangayomi/glitch/services/translate/novel_translation_runtime_glitch.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'Apple novels require an installed pair offline or on restricted cellular',
    () async {
      const channel = MethodChannel('glitch/page_translate');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      var installed = false;
      var network = ConnectivityResult.none;
      final queries = <String>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        queries.add(call.method);
        expect(call.arguments, {'source': 'ja', 'target': 'ko'});
        return installed;
      });
      final container = ProviderContainer(
        overrides: [
          onlyOnWifiStateProvider.overrideWithBuild((_, _) => true),
          novelTranslationRuntimeProviderGlitch.overrideWithValue(
            NovelTranslationRuntimeGlitch(
              ios: true,
              android: false,
              network: () async => [network],
            ),
          ),
        ],
      );
      addTearDown(() {
        container.dispose();
        messenger.setMockMethodCallHandler(channel, null);
      });
      for (network in [ConnectivityResult.none, ConnectivityResult.mobile]) {
        installed = false;
        expect(await canStartAppleNovelGlitch(container, 'ja', 'ko'), isFalse);
        installed = true;
        expect(await canStartAppleNovelGlitch(container, 'ja', 'ko'), isTrue);
      }
      network = ConnectivityResult.wifi;
      installed = false;
      expect(await canStartAppleNovelGlitch(container, 'ja', 'ko'), isTrue);
      expect(queries, List.filled(4, 'installed'));
    },
  );

  test('Android translation holds the shared service and stops on timeout until resume', () async {
    var wifi = true;
    final calls = <String>[];
    final manager = DownloadServiceGlitch(
      supported: true,
      send: (method, _) async => calls.add(method),
    );
    final runtime = NovelTranslationRuntimeGlitch(
      ios: false,
      android: true,
      downloads: manager,
      network: () async => [
        wifi ? ConnectivityResult.wifi : ConnectivityResult.mobile,
      ],
    );
    Future<bool> check(bool foreground, {int remaining = 1}) => runtime.check(
      remaining: remaining,
      foreground: foreground,
      wifiOnly: true,
    );
    try {
      expect(await check(false), isFalse);
      expect(await check(true), isTrue);
      expect(manager.running.value, isTrue);
      expect(await check(false), isTrue);
      wifi = false;
      expect(await check(false), isFalse);
      expect(manager.running.value, isTrue);
      wifi = true;
      expect(await check(false), isTrue);
      await manager.halt();
      expect(await check(false), isFalse);
      expect(await check(true), isFalse);
      manager.didChangeAppLifecycleState(AppLifecycleState.resumed);
      runtime.resume();
      expect(await check(true), isTrue);
      expect(calls, contains('stop'));
    } finally {
      await runtime.close();
    }
  });

  test(
    'iOS runs only in the foreground and holds no platform runtime',
    () async {
      var wifi = true;
      final calls = <String>[];
      final runtime = NovelTranslationRuntimeGlitch(
        ios: true,
        android: false,
        downloads: DownloadServiceGlitch(
          supported: true,
          send: (method, _) async => calls.add(method),
        ),
        network: () async => [
          wifi ? ConnectivityResult.wifi : ConnectivityResult.mobile,
        ],
      );
      Future<bool> check(bool foreground) =>
          runtime.check(remaining: 2, foreground: foreground, wifiOnly: true);
      expect(await check(true), isTrue);
      expect(await check(false), isFalse);
      expect(await check(true), isTrue);
      wifi = false;
      expect(await check(true), isFalse);
      await runtime.close();
      expect(await check(true), isFalse);
      expect(calls, isEmpty);
    },
  );
  {
    test(
      'independent translation owners retain the shared Android lease',
      () async {
        var active = false;
        final totals = <int>[];
        final manager = DownloadServiceGlitch(
          supported: true,
          send: (method, data) async {
            if (method == 'update') totals.add(data!['count'] as int);
            active = method == 'update';
          },
        );
        NovelTranslationRuntimeGlitch make() => NovelTranslationRuntimeGlitch(
          ios: false,
          android: true,
          downloads: manager,
          enabled: () async => true,
          network: () async => [ConnectivityResult.wifi],
        );
        final first = make(), second = make();
        try {
          expect(
            await first.check(remaining: 2, foreground: true, wifiOnly: true),
            isTrue,
          );
          expect(
            await second.check(remaining: 1, foreground: true, wifiOnly: true),
            isTrue,
          );
          expect(totals.last, 3);
          await first.close();
          expect(active, isTrue);
          expect(totals.last, 1);
          expect(
            await second.check(remaining: 1, foreground: false, wifiOnly: true),
            isTrue,
          );
          await second.close();
          expect(active, isFalse);
        } finally {
          await first.close();
          await second.close();
        }
      },
    );
  }
}
