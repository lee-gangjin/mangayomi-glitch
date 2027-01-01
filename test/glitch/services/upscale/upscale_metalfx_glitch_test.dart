import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/services/upscale/upscale_engine_glitch.dart';
import 'package:mangayomi/modules/manga/reader/upscale_glitch.dart';
import 'package:mangayomi/services/upscale/upscale_metalfx_glitch.dart';
import 'package:mangayomi/modules/manga/reader/remote_upscale_glitch.dart';
import 'package:mangayomi/services/upscale/remote_upscale_server_limit_glitch.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const server = RemoteUpscaleConfigGlitch(
    enabled: true,
    url: 'https://server',
    mode: 6,
    concurrency: 10,
  );

  test('Apple-only local mode cannot become a remote model', () {
    const mode = MangaUpscaleModeGlitch.metalfx;
    expect(MangaUpscaleModeGlitch.parse('metalfx'), mode);
    expect(MangaUpscaleModeGlitch.fromNative(7), mode);
    expect(mode.remoteOnly, false);
    expect(MangaUpscaleModeGlitch.local.contains(mode), metalFXPlatformGlitch);
    expect(server.modelOr(mode), mode);
    expect(
      resolveRemoteDownloadModeGlitch(server, mode),
      MangaUpscaleModeGlitch.mangajanai,
    );
    expect(
      resolveRemoteDownloadModeGlitch(server.copyWith(mode: 0), mode),
      MangaUpscaleModeGlitch.off,
    );
  });

  test(
    'MetalFX bypasses remote health/inference and reuses its local cache',
    () async {
      final dir = await Directory.systemTemp.createTemp('metalfx-routing');
      addTearDown(() => dir.delete(recursive: true));
      final source = File('${dir.path}/page')..writeAsBytesSync([1, 2, 3]);
      var calls = 0;
      var config = server;
      final engine = UpscaleEngineGlitch(
        modelDirectory: (_) async => "test-models",
        directory: () async => dir,
        serverLimit: RemoteUpscaleServerLimitGlitch(
          fetch: (_, _) async => throw StateError('unexpected health'),
        ),
        remoteConfig: () async =>
            throw StateError('unexpected remote settings'),
        remoteSnapshot: () => config,
        remoteActive: () => config.active,
        remoteProcess: (_, _) async => throw StateError('unexpected remote'),
        cancelNative: () => throw StateError('unexpected Rust'),
        metalFXProcess: (source, target, limit, cancelled) async {
          calls++;
          await File(source).copy(target);
          return 1;
        },
      );
      final output = await engine.run(UpscaleJobGlitch(), source.path, 7);
      expect(output, contains('metalfx1-'));
      config = const RemoteUpscaleConfigGlitch();
      expect(await engine.run(UpscaleJobGlitch(), source.path, 7), output);
      expect(calls, 1);
    },
  );

  test('MetalFX stays serial with ten remote slots and cancellation drains the queue', () async {
    final dir = await Directory.systemTemp.createTemp('metalfx-queue');
    addTearDown(() => dir.delete(recursive: true));
    final first = File('${dir.path}/first')..writeAsBytesSync([1, 2, 3]);
    final second = File('${dir.path}/second')..writeAsBytesSync([4, 5, 6]);
    final started = Completer<void>();
    var running = 0, peak = 0;
    final engine = UpscaleEngineGlitch(
      modelDirectory: (_) async => "test-models",
      directory: () async => dir,
      serverLimit: RemoteUpscaleServerLimitGlitch(fetch: (_, _) async => 10),
      remoteConfig: () async => server,
      remoteSnapshot: () => server,
      remoteActive: () => true,
      remoteConcurrency: () => 10,
      metalFXProcess: (source, target, limit, cancelled) async {
        running++;
        if (running > peak) peak = running;
        try {
          if (source == first.path) {
            started.complete();
            await cancelled;
            return 0;
          }
          await File(source).copy(target);
          return 1;
        } finally {
          running--;
        }
      },
    );
    await engine.prepareRemote();
    expect(engine.concurrencyLimit, 10);
    expect(engine.concurrencyFor(7), 1);
    final job = UpscaleJobGlitch();
    final one = engine.run(job, first.path, 7);
    await started.future;
    final two = engine.run(UpscaleJobGlitch(), second.path, 7);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(running, 1);
    engine.cancel(job);
    expect(await one, null);
    expect(await two, isNotNull);
    expect(peak, 1);
  });

  test(
    'bridge sends per-job cancellation and treats absent plugin as unsupported',
    () async {
      if (!metalFXPlatformGlitch) {
        expect(
          await upscaleMetalFXGlitch(
            'source',
            'target',
            1,
            Completer<void>().future,
          ),
          -3,
        );
        return;
      }
      const channel = MethodChannel('glitch/image_metalfx');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final started = Completer<void>();
      final result = Completer<int>();
      int? id;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'run') {
          id = call.arguments['id'] as int;
          started.complete();
          return result.future;
        }
        if (call.method == 'cancel') {
          expect(call.arguments['id'], id);
          result.complete(0);
        }
        return null;
      });
      final cancelled = Completer<void>();
      final run = upscaleMetalFXGlitch(
        'source',
        'target',
        100,
        cancelled.future,
      );
      await started.future;
      cancelled.complete();
      expect(await run, 0);
      messenger.setMockMethodCallHandler(channel, null);
      expect(
        await upscaleMetalFXGlitch(
          'source',
          'target',
          100,
          Completer<void>().future,
        ),
        -3,
      );
    },
  );
}
