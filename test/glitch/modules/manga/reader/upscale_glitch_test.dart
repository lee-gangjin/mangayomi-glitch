import 'dart:async';
import 'dart:io';

import 'package:image/image.dart' as img;
import 'package:mangayomi/glitch/services/download_manager/upscaled_image_glitch.dart';
import 'package:mangayomi/glitch/services/extension_upscale_glitch.dart';

import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import 'package:shiori/shiori.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/services/reader/u_chap_data_preload.dart';
import 'package:mangayomi/glitch/modules/manga/reader/upscale_glitch.dart';
import 'package:mangayomi/glitch/modules/manga/reader/remote_upscale_glitch.dart';

import '../../../services/upscale/fake_assistant_token_glitch.dart';

import 'package:mangayomi/glitch/services/upscale/upscale_engine_glitch.dart';
import 'package:mangayomi/glitch/modules/manga/reader/upscale_prefetch_glitch.dart';
import 'package:mangayomi/glitch/modules/manga/reader/upscale_options_glitch.dart';
import 'package:mangayomi/glitch/modules/manga/reader/upscale_status_glitch.dart';

class _TestPaths extends PathProviderPlatform {
  _TestPaths(this.path);
  final String path;
  @override
  Future<String?> getApplicationSupportPath() async => path;
  @override
  Future<String?> getTemporaryPath() async => path;
}

class TestSetting extends MangaUpscaleSettingGlitch {
  @override
  Future<MangaUpscaleModeGlitch> build() async => MangaUpscaleModeGlitch.off;
  @override
  Future<void> set(MangaUpscaleModeGlitch value) async {
    state = AsyncData(value);
  }
}

class TestOverride extends MangaUpscaleOverrideGlitch {
  TestOverride(super.mangaId);
  @override
  Future<MangaUpscaleModeGlitch?> build() async => null;
  @override
  Future<void> set(MangaUpscaleModeGlitch? value) async =>
      state = AsyncData(value);
}

class TestExtensionUpscale
    extends ExtensionUpscaleSettingGlitch<MangaUpscaleModeGlitch> {
  TestExtensionUpscale() : super('unused', MangaUpscaleModeGlitch.values);
  @override
  Future<Map<int, MangaUpscaleModeGlitch>> build() async => {};
}

class TestPrefetchAmount extends UpscalePrefetchAmountGlitch {
  @override
  Future<int> build() async => 3;
  @override
  Future<void> set(int value) async => state = AsyncData(value);
}

class RecordingPrefetch extends UpscalePrefetchGlitch {
  final paths = <String>[];
  @override
  Future<void> add(String path, int mode) async => paths.add(path);
}

class TestOption extends UpscaleOptionSettingGlitch {
  TestOption(super.option);
  @override
  Future<bool> build() async => option.defaultValue;
  @override
  Future<void> set(bool value) async => state = AsyncData(value);
}

void main() {
  fakeAssistantTokenGlitch();
  test(
    'local JaNai SPAN persists separately and never selects the assistant',
    () {
      const mode = MangaUpscaleModeGlitch.janaiSpan;
      const remote = RemoteUpscaleConfigGlitch(
        enabled: true,
        url: 'https://example.test',
        mode: 5,
      );
      expect(MangaUpscaleModeGlitch.parse(mode.name), mode);
      expect(MangaUpscaleModeGlitch.fromNative(8), mode);
      expect(
        MangaUpscaleModeGlitch.fromNative(5),
        MangaUpscaleModeGlitch.mangajanai,
      );
      expect(MangaUpscaleModeGlitch.local, contains(mode));
      expect(mode.remoteOnly, false);
      expect(remote.activeFor(8), false);
      expect(remote.modelOr(mode), mode);
      expect(
        resolveRemoteDownloadModeGlitch(remote, mode),
        MangaUpscaleModeGlitch.mangajanai,
      );
      expect(
        resolveRemoteDownloadModeGlitch(remote.copyWith(mode: 0), mode),
        MangaUpscaleModeGlitch.off,
      );
    },
  );

  test('download mode is independent and display defaults persist', () async {
    final directory = Directory.systemTemp.createTempSync('upscale-options');
    final previous = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _TestPaths(directory.path);
    final container = ProviderContainer(
      overrides: [
        availableMangaUpscaleModesProviderGlitch.overrideWith(
          (ref) => MangaUpscaleModeGlitch.local,
        ),
      ],
    );
    addTearDown(() {
      container.dispose();
      PathProviderPlatform.instance = previous;
      directory.deleteSync(recursive: true);
    });
    expect(
      await container.read(downloadUpscaleProviderGlitch.future),
      MangaUpscaleModeGlitch.off,
    );
    await container
        .read(downloadUpscaleProviderGlitch.notifier)
        .set(MangaUpscaleModeGlitch.realcugan);
    await container
        .read(mangaUpscaleProviderGlitch.notifier)
        .set(MangaUpscaleModeGlitch.anime4k);
    container.invalidate(downloadUpscaleProviderGlitch);
    expect(
      await container.read(downloadUpscaleProviderGlitch.future),
      MangaUpscaleModeGlitch.realcugan,
    );
    expect(
      await container.read(mangaUpscaleProviderGlitch.future),
      MangaUpscaleModeGlitch.anime4k,
    );
    for (final option in UpscaleOptionGlitch.values) {
      final provider = upscaleOptionProviderGlitch(option);
      expect(
        await container.read(provider.future),
        option == UpscaleOptionGlitch.label,
      );
      await container.read(provider.notifier).set(!option.defaultValue);
      container.invalidate(provider);
      expect(await container.read(provider.future), !option.defaultValue);
    }
  });

  testWidgets(
    'queue dots sit left of label, toggle independently and pass taps through',
    (tester) async {
      final container = ProviderContainer(
        overrides: [
          availableMangaUpscaleModesProviderGlitch.overrideWith(
            (ref) => MangaUpscaleModeGlitch.local,
          ),
          for (final option in UpscaleOptionGlitch.values)
            upscaleOptionProviderGlitch(option)
                .overrideWith(() => TestOption(option)),
        ],
      );
      addTearDown(container.dispose);
      final label = upscaleOptionProviderGlitch(UpscaleOptionGlitch.label);
      final queue = upscaleOptionProviderGlitch(UpscaleOptionGlitch.queue);
      await container.read(label.future);
      await container.read(queue.future);
      upscaleQueueStatusGlitch.value = [
        UpscaleStageGlitch.ready,
        UpscaleStageGlitch.ready,
        UpscaleStageGlitch.ready,
        UpscaleStageGlitch.processing,
        UpscaleStageGlitch.waiting,
      ];
      addTearDown(() => upscaleQueueStatusGlitch.value = []);
      var taps = 0;
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: Scaffold(
              body: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => taps++,
                child: const Center(
                  child: UpscaleStatusGlitch(label: 'Anime4K 2×'),
                ),
              ),
            ),
          ),
        ),
      );
      expect(find.text('Anime4K 2×'), findsOneWidget);
      Finder dots() => find.byWidgetPredicate(
        (w) =>
            w is DecoratedBox &&
            w.decoration is BoxDecoration &&
            (w.decoration as BoxDecoration).shape == BoxShape.circle,
      );
      expect(dots(), findsNothing);
      await container.read(queue.notifier).set(true);
      await tester.pump();
      expect(dots(), findsNWidgets(5));
      final colors = tester
          .widgetList<DecoratedBox>(dots())
          .map((w) => (w.decoration as BoxDecoration).color)
          .toList();
      expect(colors, [
        Colors.greenAccent,
        Colors.greenAccent,
        Colors.greenAccent,
        Colors.lightBlueAccent,
        Colors.white38,
      ]);
      expect(
        tester.getTopRight(dots().last).dx,
        lessThan(tester.getTopLeft(find.text('Anime4K 2×')).dx),
      );
      expect(tester.getSize(dots().first), const Size(4, 4));
      await tester.tapAt(tester.getCenter(find.text('Anime4K 2×')));
      expect(taps, 1);
      await container.read(label.notifier).set(false);
      await tester.pump();
      expect(find.text('Anime4K 2×'), findsNothing);
      expect(dots(), findsNWidgets(5));
      await container.read(queue.notifier).set(false);
      await tester.pump();
      expect(dots(), findsNothing);
    },
  );

  for (final extension in ['png', 'jpg', 'webp', 'avif']) {
    testWidgets(
      '$extension download label is independent with reading upscale on or off',
      (tester) async {
        final dir = Directory.systemTemp.createTempSync('upscale-saved-reader');
        final input = File('${dir.path}/input.png')
          ..writeAsBytesSync(img.encodePng(img.Image(width: 6, height: 10)));
        if (extension != 'png') {
          input.writeAsBytesSync(
            File(
              'test/glitch/services/download_manager/fixtures/upscale_output_glitch.$extension',
            ).readAsBytesSync(),
          );
        }
        final saved = '${dir.path}/saved.$extension';
        await tester.runAsync(
          () => writeUpscaledImageGlitch(input.path, saved),
        );
        final container = ProviderContainer(
          overrides: [
            availableMangaUpscaleModesProviderGlitch.overrideWith(
              (ref) => MangaUpscaleModeGlitch.local,
            ),
            mangaUpscaleProviderGlitch.overrideWith(TestSetting.new),
            for (final option in UpscaleOptionGlitch.values)
              upscaleOptionProviderGlitch(option)
                  .overrideWith(() => TestOption(option)),
            upscaleRunnerProviderGlitch.overrideWithValue((_, _, _) async {
              fail('Already processed page must not run again');
            }),
          ],
        );
        addTearDown(() {
          container.dispose();
          dir.deleteSync(recursive: true);
        });
        await container.read(mangaUpscaleProviderGlitch.future);
        final downloadLabel = upscaleOptionProviderGlitch(
          UpscaleOptionGlitch.downloadLabel,
        );
        for (final option in UpscaleOptionGlitch.values) {
          await container.read(upscaleOptionProviderGlitch(option).future);
        }
        await container
            .read(
              upscaleOptionProviderGlitch(UpscaleOptionGlitch.label).notifier,
            )
            .set(false);
        await container
            .read(
              upscaleOptionProviderGlitch(UpscaleOptionGlitch.queue).notifier,
            )
            .set(true);
        final rect = const Rect.fromLTWH(0, 0, 3, 10);
        final data = UChapDataPreload(
          null,
          null,
          null,
          true,
          null,
          0,
          null,
          0,
          localImagePath: saved,
          srcRect: rect,
        );
        for (final mode in [
          MangaUpscaleModeGlitch.off,
          MangaUpscaleModeGlitch.realcugan,
        ]) {
          await container.read(mangaUpscaleProviderGlitch.notifier).set(mode);
          await container.read(downloadLabel.notifier).set(true);
          await tester.pumpWidget(
            UncontrolledProviderScope(
              container: container,
              child: MaterialApp(
                home: MangaUpscaleGlitch(
                  key: ValueKey(mode),
                  data: data,
                  image: const AssetImage('unused'),
                  builder: (page, scale, _) {
                    expect(identical(page, data), isTrue);
                    expect(page.srcRect, rect);
                    expect(scale, 1);
                    return const SizedBox(width: 200, height: 200);
                  },
                ),
              ),
            ),
          );
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 30)),
          );
          for (
            var i = 0;
            i < 20 && find.text('Download upscaled').evaluate().isEmpty;
            i++
          ) {
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 10)),
            );
            await tester.pump();
          }
          await tester.pump(const Duration(seconds: 1));
          expect(find.text('Download upscaled'), findsOneWidget);
          expect(find.textContaining('Processing'), findsNothing);
          expect(
            find.byWidgetPredicate(
              (w) =>
                  w is DecoratedBox &&
                  w.decoration is BoxDecoration &&
                  (w.decoration as BoxDecoration).shape == BoxShape.circle,
            ),
            findsNothing,
          );
          await container.read(downloadLabel.notifier).set(false);
          await tester.pump();
          expect(find.text('Download upscaled'), findsNothing);
          await tester.pumpWidget(const SizedBox());
        }
      },
    );
  }

  setUpAll(() => UpscaleEngineGlitch.instance);
  test(
    'prefetch amount defaults to three and persists zero and bounds',
    () async {
      final dir = Directory.systemTemp.createTempSync('upscale-ahead');
      final previous = PathProviderPlatform.instance;
      PathProviderPlatform.instance = _TestPaths(dir.path);
      final container = ProviderContainer(
        overrides: [
          availableMangaUpscaleModesProviderGlitch.overrideWith(
            (ref) => MangaUpscaleModeGlitch.local,
          ),
        ],
      );
      addTearDown(() {
        container.dispose();
        PathProviderPlatform.instance = previous;
        dir.deleteSync(recursive: true);
      });
      expect(
        await container.read(upscalePrefetchAmountProviderGlitch.future),
        3,
      );
      for (final value in [0, 5, 10]) {
        await container
            .read(upscalePrefetchAmountProviderGlitch.notifier)
            .set(value);
        container.invalidate(upscalePrefetchAmountProviderGlitch);
        expect(
          await container.read(upscalePrefetchAmountProviderGlitch.future),
          value,
        );
      }
      await expectLater(
        container.read(upscalePrefetchAmountProviderGlitch.notifier).set(11),
        throwsRangeError,
      );
      final file = File('${dir.path}/glitch_upscale_prefetch');
      for (final invalid in ['-1', '11', 'broken']) {
        file.writeAsStringSync(invalid);
        container.invalidate(upscalePrefetchAmountProviderGlitch);
        expect(
          await container.read(upscalePrefetchAmountProviderGlitch.future),
          3,
        );
      }
    },
  );

  testWidgets(
    'prefetch choice controls the forward window without extra text',
    (tester) async {
      final container = ProviderContainer(
        overrides: [
          availableMangaUpscaleModesProviderGlitch.overrideWith(
            (ref) => MangaUpscaleModeGlitch.local,
          ),
          mangaUpscaleProviderGlitch.overrideWith(TestSetting.new),
          upscalePrefetchAmountProviderGlitch.overrideWith(
            TestPrefetchAmount.new,
          ),
        ],
      );
      addTearDown(container.dispose);
      await container.read(mangaUpscaleProviderGlitch.future);
      await container.read(upscalePrefetchAmountProviderGlitch.future);
      await container
          .read(mangaUpscaleProviderGlitch.notifier)
          .set(MangaUpscaleModeGlitch.anime4k);
      late WidgetRef readerRef;
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: Scaffold(
              body: Consumer(
                builder: (_, ref, _) {
                  readerRef = ref;
                  return const UpscalePrefetchAmountTileGlitch();
                },
              ),
            ),
          ),
        ),
      );
      expect(find.text('3'), findsOneWidget);
      expect(
        tester.widget<ShioriSliderRow>(find.byType(ShioriSliderRow)).subtitle,
        isNull,
      );
      expect(tester.widget<Slider>(find.byType(Slider)).divisions, 10);
      final prefetch = RecordingPrefetch();
      void check(int amount) {
        prefetch.paths.clear();
        final mode = prefetch.beginSession(readerRef, null);
        prefetch.prepareQueue(
          List.generate(
            15,
            (i) => UChapDataPreload(null, null, null, false, null, i, null, i),
          ),
          2,
          mode,
        );
        expect(prefetch.aheadFor(1, mode), amount > 1 ? amount : 1);
        expect(prefetch.aheadFor(6, mode), 6);
        for (var index = 1; index <= 9; index++) {
          prefetch.maybeAdd(
            index: index,
            startIdx: 2,
            path: '$index',
            mode: mode,
          );
        }
        expect(prefetch.paths, [
          '2',
          for (var i = 3; i < 3 + amount; i++) '$i',
        ]);
      }

      check(3);
      tester.widget<Slider>(find.byType(Slider)).onChanged!(5);
      await tester.pumpAndSettle();
      expect(find.text('5'), findsOneWidget);
      check(5);
      await container.read(upscalePrefetchAmountProviderGlitch.notifier).set(0);
      check(0);
      prefetch.paths.clear();
      await container
          .read(mangaUpscaleProviderGlitch.notifier)
          .set(MangaUpscaleModeGlitch.off);
      final mode = prefetch.beginSession(readerRef, null);
      expect(prefetch.aheadFor(1, mode), 1);
      prefetch.maybeAdd(index: 3, startIdx: 2, path: '3', mode: mode);
      expect(prefetch.paths, isEmpty);
    },
  );
  testWidgets('prefetched next page appears during the scroll idle gate', (
    tester,
  ) async {
    final directory = Directory.systemTemp.createTempSync('upscale-ready');
    final previous = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _TestPaths(directory.path);
    final engine = UpscaleEngineGlitch.instance;
    final scrolling = Object();
    final visible = ValueNotifier(false);
    addTearDown(() {
      engine.setPaused(scrolling, false);
      PathProviderPlatform.instance = previous;
      visible.dispose();
      directory.deleteSync(recursive: true);
    });
    final source = File('${directory.path}/next.png')
      ..writeAsBytesSync([1, 2, 3]);
    final data = UChapDataPreload(
      null,
      null,
      null,
      true,
      null,
      1,
      null,
      1,
      localImagePath: source.path,
    );
    var runs = 0;
    final container = ProviderContainer(
      overrides: [
        availableMangaUpscaleModesProviderGlitch.overrideWith(
          (ref) => MangaUpscaleModeGlitch.local,
        ),
        mangaUpscaleProviderGlitch.overrideWith(TestSetting.new),
        upscaleRunnerProviderGlitch.overrideWithValue((job, path, mode) async {
          runs++;
          return null;
        }),
      ],
    );
    addTearDown(container.dispose);
    await container.read(mangaUpscaleProviderGlitch.future);
    await container
        .read(mangaUpscaleProviderGlitch.notifier)
        .set(MangaUpscaleModeGlitch.realcugan);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: ValueListenableBuilder<bool>(
            valueListenable: visible,
            builder: (_, isVisible, _) => MangaUpscaleGlitch(
              data: data,
              visible: isVisible,
              image: const AssetImage('unused'),
              builder: (page, ratio, _) => Text('ratio=$ratio'),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('ratio=1'), findsOneWidget);
    await tester.runAsync(() async {
      final cache = Directory('${directory.path}/upscale_glitch_v1')
        ..createSync();
      final key = await upscaleSourceHashGlitch(source.path);
      final output = File('${cache.path}/3-se5-$key.jpg')
        ..writeAsBytesSync([4, 5, 6]);
      final prefetch = UpscaleJobGlitch(background: true);
      expect(
        await engine
            .run(prefetch, source.path, 3)
            .timeout(const Duration(seconds: 5)),
        output.path,
      );
      engine.cancel(prefetch);
    });
    engine.setPaused(scrolling, true);
    visible.value = true;
    await tester.pump();
    for (var i = 0; i < 10 && find.text('ratio=2').evaluate().isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
    expect(find.text('ratio=2'), findsOneWidget);
    expect(runs, 0);
    await tester.pumpWidget(const SizedBox());
  });

  test(
    'missing settings disable upscale and saved choices survive reload',
    () async {
      final dir = Directory.systemTemp.createTempSync('upscale-settings');
      final previous = PathProviderPlatform.instance;
      PathProviderPlatform.instance = _TestPaths(dir.path);
      addTearDown(() {
        PathProviderPlatform.instance = previous;
        dir.deleteSync(recursive: true);
      });
      Future<MangaUpscaleModeGlitch> load() async {
        final container = ProviderContainer(
          overrides: [
            availableMangaUpscaleModesProviderGlitch.overrideWith(
              (ref) => MangaUpscaleModeGlitch.local,
            ),
          ],
        );
        try {
          return await container.read(mangaUpscaleProviderGlitch.future);
        } finally {
          container.dispose();
        }
      }

      expect(await load(), MangaUpscaleModeGlitch.off);
      for (final mode in MangaUpscaleModeGlitch.values) {
        final container = ProviderContainer(
          overrides: [
            availableMangaUpscaleModesProviderGlitch.overrideWith(
              (ref) => MangaUpscaleModeGlitch.local,
            ),
          ],
        );
        await container.read(mangaUpscaleProviderGlitch.future);
        await container.read(mangaUpscaleProviderGlitch.notifier).set(mode);
        container.dispose();
        expect(await load(), mode);
      }
      final file = File('${dir.path}/glitch_manga_upscale');
      for (final value in ['', 'unknown']) {
        await file.writeAsString(value);
        expect(await load(), MangaUpscaleModeGlitch.off);
      }
      expect(MangaUpscaleModeGlitch.waifu2x.nativeMode, 1);
      expect(MangaUpscaleModeGlitch.anime4k.nativeMode, 2);
      expect(MangaUpscaleModeGlitch.realcugan.nativeMode, 3);
      expect(MangaUpscaleModeGlitch.realesrgan.nativeMode, 4);
      expect(MangaUpscaleModeGlitch.mangajanai.nativeMode, 5);
      expect(MangaUpscaleModeGlitch.parse('illustrationjanai').nativeMode, 5);
      expect(
        MangaUpscaleModeGlitch.fromNative(6),
        MangaUpscaleModeGlitch.mangajanai,
      );
      expect(MangaUpscaleModeGlitch.local.map((m) => m.nativeMode), [
        0,
        2,
        1,
        3,
        4,
        if (Platform.isIOS || Platform.isMacOS) 7,
        8,
      ]);
      expect(MangaUpscaleModeGlitch.parse('remote').title(true), '글리치 어시스턴트');
      const server = RemoteUpscaleConfigGlitch(enabled: true, url: 'http://s');
      expect(
        resolveRemoteDownloadModeGlitch(
          server.copyWith(mode: 6),
          MangaUpscaleModeGlitch.realcugan,
        ),
        MangaUpscaleModeGlitch.mangajanai,
      );
      expect(
        resolveRemoteDownloadModeGlitch(
          server,
          MangaUpscaleModeGlitch.realcugan,
        ),
        MangaUpscaleModeGlitch.realcugan,
      );
      expect(
        resolveRemoteDownloadModeGlitch(
          const RemoteUpscaleConfigGlitch(mode: 6),
          MangaUpscaleModeGlitch.realcugan,
        ),
        MangaUpscaleModeGlitch.off,
      );
      const address = RemoteUpscaleConfigGlitch(url: 'http://s');
      expect(address.active, isFalse);
      expect(address.activeFor(-1), isTrue);
      expect(address.activeFor(3), isFalse);
      expect(address.modelFor(-1), 5);
      expect(address.copyWith(mode: 4).modelFor(-1), 4);
      expect(server.modelFor(3), 3);
      expect(
        resolveRemoteDownloadModeGlitch(address, MangaUpscaleModeGlitch.remote),
        MangaUpscaleModeGlitch.mangajanai,
      );
      expect(
        resolveRemoteDownloadModeGlitch(
          address,
          MangaUpscaleModeGlitch.realcugan,
        ),
        MangaUpscaleModeGlitch.off,
      );
      expect(
        MangaUpscaleModeGlitch.parse('illustrationjanai').title(true),
        'JaNai',
      );
      expect(
        MangaUpscaleModeGlitch.parse('realesrgan').title(false),
        'Real-ESRGAN',
      );
    },
  );

  test('manga overrides persist, inherit defaults and stay isolated', () async {
    final dir = Directory.systemTemp.createTempSync('upscale-overrides');
    final previous = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _TestPaths(dir.path);
    addTearDown(() {
      PathProviderPlatform.instance = previous;
      dir.deleteSync(recursive: true);
    });
    var container = ProviderContainer(
      overrides: [
        availableMangaUpscaleModesProviderGlitch.overrideWith(
          (ref) => MangaUpscaleModeGlitch.local,
        ),
      ],
    );
    await container.read(mangaUpscaleProviderGlitch.future);
    await container.read(extensionMangaUpscaleProviderGlitch.future);
    for (final id in [1, 2]) {
      await container.read(mangaUpscaleOverrideProviderGlitch(id).future);
    }
    MangaUpscaleModeGlitch? mode(int id) =>
        container.read(effectiveMangaUpscaleProviderGlitch(id)).asData?.value;
    expect(mode(1), MangaUpscaleModeGlitch.off);
    await container
        .read(mangaUpscaleProviderGlitch.notifier)
        .set(MangaUpscaleModeGlitch.anime4k);
    expect(mode(1), MangaUpscaleModeGlitch.anime4k);
    await container
        .read(mangaUpscaleOverrideProviderGlitch(1).notifier)
        .set(MangaUpscaleModeGlitch.off);
    expect(mode(1), MangaUpscaleModeGlitch.off);
    expect(mode(2), MangaUpscaleModeGlitch.anime4k);
    await container
        .read(mangaUpscaleProviderGlitch.notifier)
        .set(MangaUpscaleModeGlitch.waifu2x);
    expect(mode(1), MangaUpscaleModeGlitch.off);
    expect(mode(2), MangaUpscaleModeGlitch.waifu2x);
    container.dispose();
    container = ProviderContainer(
      overrides: [
        availableMangaUpscaleModesProviderGlitch.overrideWith(
          (ref) => MangaUpscaleModeGlitch.local,
        ),
      ],
    );
    addTearDown(container.dispose);
    await container.read(mangaUpscaleProviderGlitch.future);
    await container.read(extensionMangaUpscaleProviderGlitch.future);
    await container.read(mangaUpscaleOverrideProviderGlitch(1).future);
    expect(mode(1), MangaUpscaleModeGlitch.off);
    await container
        .read(mangaUpscaleOverrideProviderGlitch(1).notifier)
        .set(null);
    expect(mode(1), MangaUpscaleModeGlitch.waifu2x);
    container.invalidate(mangaUpscaleOverrideProviderGlitch(1));
    expect(
      await container.read(mangaUpscaleOverrideProviderGlitch(1).future),
      isNull,
    );
  });

  testWidgets(
    'changing visible page cancels pending work and starts next page',
    (tester) async {
      final visible = ValueNotifier<int?>(0);
      final jobs = <UpscaleJobGlitch>[];
      final results = <Completer<String?>>[];
      final paths = <String>[];
      final container = ProviderContainer(
        overrides: [
          availableMangaUpscaleModesProviderGlitch.overrideWith(
            (ref) => MangaUpscaleModeGlitch.local,
          ),
          mangaUpscaleProviderGlitch.overrideWith(TestSetting.new),
          upscaleRunnerProviderGlitch.overrideWithValue((job, path, mode) {
            jobs.add(job);
            paths.add(path);
            final result = Completer<String?>();
            results.add(result);
            return result.future;
          }),
        ],
      );
      addTearDown(container.dispose);
      addTearDown(visible.dispose);
      await container.read(mangaUpscaleProviderGlitch.future);
      await container
          .read(mangaUpscaleProviderGlitch.notifier)
          .set(MangaUpscaleModeGlitch.waifu2x);
      final pages = List.generate(
        2,
        (i) => UChapDataPreload(
          null,
          null,
          null,
          true,
          null,
          i,
          null,
          i,
          localImagePath: '/pending-$i.png',
        ),
      );
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: Scaffold(
              body: Column(
                children: [
                  for (var i = 0; i < 2; i++)
                    ValueListenableBuilder<int?>(
                      valueListenable: visible,
                      builder: (context, index, _) => MangaUpscaleGlitch(
                        data: pages[i],
                        visible: index == i,
                        image: const AssetImage('unused'),
                        builder: (data, ratio, _) => SizedBox(
                          width: 100,
                          height: 100,
                          child: Text('page-$i-path-${data.localImagePath}'),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 30)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
      expect(paths, ['/pending-0.png']);
      visible.value = 1;
      await tester.pump();
      expect(jobs.first.cancelled, isTrue);
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 30)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
      expect(paths, ['/pending-0.png', '/pending-1.png']);
      final interaction = Object();
      final engine = UpscaleEngineGlitch.instance;
      addTearDown(() => engine.setPaused(interaction, false));
      engine.setPaused(interaction, true);
      results[1].complete('/enhanced-1.png');
      await tester.pump();
      expect(find.text('page-1-path-/pending-1.png'), findsOneWidget);
      expect(find.text('page-1-path-/enhanced-1.png'), findsNothing);
      engine.setPaused(interaction, false);
      await tester.pump();
      results[0].complete('/obsolete-0.png');
      await tester.pump();
      expect(find.text('page-1-path-/enhanced-1.png'), findsOneWidget);
      expect(find.text('page-0-path-/pending-0.png'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'a scrolled page keeps its running job on screen and releases it off screen',
    (tester) async {
      final jobs = <UpscaleJobGlitch>[];
      final container = ProviderContainer(
        overrides: [
          availableMangaUpscaleModesProviderGlitch.overrideWith(
            (ref) => MangaUpscaleModeGlitch.local,
          ),
          mangaUpscaleProviderGlitch.overrideWith(TestSetting.new),
          for (final option in UpscaleOptionGlitch.values)
            upscaleOptionProviderGlitch(option)
                .overrideWith(() => TestOption(option)),
          upscaleRunnerProviderGlitch.overrideWithValue((job, path, mode) {
            jobs.add(job);
            return Completer<String?>().future;
          }),
        ],
      );
      addTearDown(container.dispose);
      await container.read(mangaUpscaleProviderGlitch.future);
      await container
          .read(mangaUpscaleProviderGlitch.notifier)
          .set(MangaUpscaleModeGlitch.realcugan);
      final pages = List.generate(
        3,
        (i) => UChapDataPreload(
          null,
          null,
          null,
          true,
          null,
          i,
          null,
          i,
          localImagePath: '/scroll-$i.png',
        ),
      );
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: Column(
                  children: [
                    for (var i = 0; i < 3; i++)
                      SizedBox(
                        height: 400,
                        child: MangaUpscaleGlitch(
                          data: pages[i],
                          image: const AssetImage('unused'),
                          builder: (data, ratio, _) => Text('page-$i'),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      Future<void> settle() async {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pump();
      }

      await settle();
      expect(jobs, hasLength(2));
      expect(jobs.map((job) => job.cancelled), everyElement(isFalse));
      await tester.drag(
        find.byType(SingleChildScrollView),
        const Offset(0, -100),
      );
      await settle();
      expect(jobs, hasLength(2));
      expect(jobs.map((job) => job.cancelled), everyElement(isFalse));
      await tester.drag(
        find.byType(SingleChildScrollView),
        const Offset(0, -700),
      );
      await settle();
      expect(find.text('page-0', skipOffstage: false), findsOneWidget);
      expect(jobs.first.cancelled, isTrue);
      expect(jobs[1].cancelled, isFalse);
      expect(jobs, hasLength(3));
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('each oversized page reports its limit after becoming visible', (
    tester,
  ) async {
    final container = ProviderContainer(
      overrides: [
        availableMangaUpscaleModesProviderGlitch.overrideWith(
          (ref) => MangaUpscaleModeGlitch.local,
        ),
        mangaUpscaleProviderGlitch.overrideWith(TestSetting.new),
        for (final option in UpscaleOptionGlitch.values)
          upscaleOptionProviderGlitch(option)
              .overrideWith(() => TestOption(option)),
        upscaleRunnerProviderGlitch.overrideWithValue((job, path, mode) async {
          job.failure = 'size_limit';
          return null;
        }),
      ],
    );
    addTearDown(container.dispose);
    await container.read(mangaUpscaleProviderGlitch.future);
    await container.read(
      upscaleOptionProviderGlitch(UpscaleOptionGlitch.queue).future,
    );
    await container
        .read(upscaleOptionProviderGlitch(UpscaleOptionGlitch.queue).notifier)
        .set(true);
    await container
        .read(mangaUpscaleProviderGlitch.notifier)
        .set(MangaUpscaleModeGlitch.anime4k);
    final pages = List.generate(
      2,
      (i) => UChapDataPreload(
        null,
        null,
        null,
        true,
        null,
        i,
        null,
        i,
        localImagePath: '/large-$i.png',
      ),
    );
    Future<void> show(int index, {bool visible = true}) async {
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: Scaffold(
              body: MangaUpscaleGlitch(
                data: pages[index],
                visible: visible,
                image: const AssetImage('unused'),
                builder: (_, _, _) => const SizedBox(width: 100, height: 100),
              ),
            ),
          ),
        ),
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 30)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
    }

    await show(0);
    expect(find.text('Original · Size limit'), findsOneWidget);
    await show(0, visible: false);
    expect(find.text('Original · Size limit'), findsOneWidget);
    await show(1, visible: false);
    Color? currentDot() {
      final finder = find.byKey(const ValueKey('upscale-current-stage'));
      if (finder.evaluate().isEmpty) return null;
      final box = find.descendant(
        of: finder,
        matching: find.byType(DecoratedBox),
      );
      return (tester.widget<DecoratedBox>(box).decoration as BoxDecoration)
          .color;
    }

    expect(find.text('Anime4K'), findsOneWidget);
    expect(find.textContaining('Waiting'), findsNothing);
    expect(currentDot(), Colors.white38);
    await show(1);
    expect(find.text('Original · Size limit'), findsOneWidget);
    expect(find.textContaining('Processing'), findsNothing);
    expect(currentDot(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'toggle shows original first, applies AI, and restores original',
    (tester) async {
      final result = Completer<String?>();
      var calls = 0;
      final data = UChapDataPreload(
        null,
        null,
        null,
        true,
        null,
        0,
        null,
        0,
        localImagePath: '/original.png',
        srcRect: const Rect.fromLTWH(10, 20, 30, 40),
      );
      final container = ProviderContainer(
        overrides: [
          availableMangaUpscaleModesProviderGlitch.overrideWith(
            (ref) => MangaUpscaleModeGlitch.local,
          ),
          mangaUpscaleProviderGlitch.overrideWith(TestSetting.new),
          for (final option in UpscaleOptionGlitch.values)
            upscaleOptionProviderGlitch(option)
                .overrideWith(() => TestOption(option)),
          upscaleRunnerProviderGlitch.overrideWithValue((job, path, mode) {
            calls++;
            expect(path, '/original.png');
            return result.future;
          }),
        ],
      );
      addTearDown(container.dispose);
      await container.read(mangaUpscaleProviderGlitch.future);
      await container.read(
        upscaleOptionProviderGlitch(UpscaleOptionGlitch.queue).future,
      );
      await container
          .read(upscaleOptionProviderGlitch(UpscaleOptionGlitch.queue).notifier)
          .set(true);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: Scaffold(
              body: Column(
                children: [
                  const MangaUpscaleTileGlitch(),
                  MangaUpscaleGlitch(
                    data: data,
                    image: const AssetImage('unused'),
                    builder: (page, scale, ready) {
                      if (scale == 2) ready();
                      return SizedBox(
                        width: 150,
                        height: 150,
                        child: Text('${page.localImagePath}:$scale'),
                      );
                    },
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(seconds: 1));
      expect(calls, 0);
      final originalElement = tester.element(find.text('/original.png:1'));
      await container
          .read(mangaUpscaleProviderGlitch.notifier)
          .set(MangaUpscaleModeGlitch.anime4k);
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 30)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(calls, 1);
      expect(find.text('/original.png:1'), findsOneWidget);
      expect(
        tester.element(find.text('/original.png:1')),
        same(originalElement),
      );
      result.complete('/enhanced.png');
      await tester.pump();
      await tester.pump();
      expect(find.text('/enhanced.png:2'), findsOneWidget);
      expect(find.text('Anime4K 2×'), findsNothing);
      expect(
        find.descendant(
          of: find.byType(UpscaleStatusGlitch),
          matching: find.text('Anime4K'),
        ),
        findsOneWidget,
      );
      expect(
        tester
            .widget<ShioriStatusDot>(
              find.byKey(const ValueKey('upscale-current-stage')),
            )
            .color,
        upscaleStageColorGlitch(UpscaleStageGlitch.ready),
      );
      expect(data.localImagePath, '/original.png');
      expect(data.srcRect, const Rect.fromLTWH(10, 20, 30, 40));
      await container
          .read(mangaUpscaleProviderGlitch.notifier)
          .set(MangaUpscaleModeGlitch.off);
      await tester.pump();
      expect(find.text('/original.png:1'), findsOneWidget);
      expect(
        tester.element(find.text('/original.png:1')),
        same(originalElement),
      );
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets('late AI completion cannot re-enable a disabled page', (
    tester,
  ) async {
    final result = Completer<String?>();
    final container = ProviderContainer(
      overrides: [
        availableMangaUpscaleModesProviderGlitch.overrideWith(
          (ref) => MangaUpscaleModeGlitch.local,
        ),
        mangaUpscaleProviderGlitch.overrideWith(TestSetting.new),
        upscaleRunnerProviderGlitch.overrideWithValue(
          (job, path, mode) => result.future,
        ),
      ],
    );
    addTearDown(container.dispose);
    await container.read(mangaUpscaleProviderGlitch.future);
    await container
        .read(mangaUpscaleProviderGlitch.notifier)
        .set(MangaUpscaleModeGlitch.anime4k);
    final data = UChapDataPreload(
      null,
      null,
      null,
      true,
      null,
      0,
      null,
      0,
      localImagePath: '/original.png',
    );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: MangaUpscaleGlitch(
            data: data,
            image: const AssetImage('unused'),
            builder: (page, scale, ready) =>
                SizedBox(width: 100, height: 100, child: Text('$scale')),
          ),
        ),
      ),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 30)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await container
        .read(mangaUpscaleProviderGlitch.notifier)
        .set(MangaUpscaleModeGlitch.off);
    await tester.pump();
    result.complete('/enhanced.png');
    await tester.pump();
    await tester.pump();
    expect(find.text('1'), findsOneWidget);
    expect(find.text('2'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('manga upscale uses the shared choice sheet', (tester) async {
    final container = ProviderContainer(
      overrides: [
        availableMangaUpscaleModesProviderGlitch.overrideWith(
          (ref) => MangaUpscaleModeGlitch.local,
        ),
        extensionMangaUpscaleProviderGlitch.overrideWith(
          TestExtensionUpscale.new,
        ),
        mangaUpscaleProviderGlitch.overrideWith(TestSetting.new),
        mangaUpscaleOverrideProviderGlitch(41)
            .overrideWith(() => TestOverride(41)),
      ],
    );
    addTearDown(container.dispose);
    await container.read(mangaUpscaleProviderGlitch.future);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          home: Scaffold(body: MangaUpscaleTileGlitch()),
        ),
      ),
    );
    expect(tester.widget<ListTile>(find.byType(ListTile)).subtitle, isNull);
    expect(find.text('Off'), findsOneWidget);
    await tester.tap(find.text('Manga upscale'));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsOneWidget);
    expect(find.text('Glitch Assistant'), findsOneWidget);
    expect(find.text('Real-ESRGAN'), findsOneWidget);
    expect(find.text('MangaJaNai'), findsNothing);
    expect(find.text('Video'), findsNothing);
    expect(find.text('Frame interpolation'), findsNothing);
    expect(find.text('waifu2x'), findsOneWidget);
    expect(find.textContaining('Lightweight CNN'), findsNothing);
    await tester.tap(find.text('waifu2x'));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsNothing);
    expect(find.text('waifu2x'), findsOneWidget);
    expect(
      container.read(mangaUpscaleProviderGlitch).requireValue,
      MangaUpscaleModeGlitch.waifu2x,
    );
    await tester.tap(find.text('Manga upscale'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Anime4K').first);
    await tester.pump();
    expect(
      container.read(mangaUpscaleProviderGlitch).requireValue,
      MangaUpscaleModeGlitch.anime4k,
    );
    await container.read(mangaUpscaleOverrideProviderGlitch(41).future);
    await container.read(extensionMangaUpscaleProviderGlitch.future);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          home: Scaffold(body: MangaUpscaleTileGlitch(mangaId: 41)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Manga upscale'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Real-CUGAN'));
    await tester.pumpAndSettle();
    expect(
      container.read(mangaUpscaleOverrideProviderGlitch(41)).requireValue,
      MangaUpscaleModeGlitch.realcugan,
    );
    expect(
      container.read(mangaUpscaleProviderGlitch).requireValue,
      MangaUpscaleModeGlitch.anime4k,
    );
    await tester.tap(find.text('Manga upscale'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Use extension default'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Use extension default'));
    await tester.pumpAndSettle();
    expect(
      container.read(mangaUpscaleOverrideProviderGlitch(41)).requireValue,
      isNull,
    );
    expect(find.text('Anime4K'), findsOneWidget);
  });
  test('enhanced page uses the original crop without changing the source', () {
    final source = UChapDataPreload(null, null, null, true, null, 0, null, 0);
    const crop = Rect.fromLTWH(100, 20, 600, 900);
    final output = upscaledPageGlitch(source, '/enhanced.png', cropRect: crop);
    expect(output.srcRect, const Rect.fromLTWH(200, 40, 1200, 1800));
    expect(source.srcRect, isNull);
    expect(upscaledPageGlitch(source, '/enhanced.png').srcRect, isNull);
  });

  test('split page source coordinates scale without mutating original', () {
    final source = UChapDataPreload(
      null,
      null,
      null,
      true,
      null,
      0,
      null,
      0,
      srcRect: const Rect.fromLTWH(10, 20, 30, 40),
    );
    final output = upscaledPageGlitch(
      source,
      '/enhanced.png',
      cropRect: const Rect.fromLTWH(1, 2, 100, 200),
    );
    expect(output.srcRect, const Rect.fromLTWH(20, 40, 60, 80));
    expect(source.srcRect, const Rect.fromLTWH(10, 20, 30, 40));
    expect(source.resolvedFilePath, isNull);
  });

  testWidgets('continuous page keeps the list width even for a narrow image', (
    tester,
  ) async {
    final directory = Directory.systemTemp.createTempSync('upscale-width');
    final previous = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _TestPaths(directory.path);
    addTearDown(() {
      PathProviderPlatform.instance = previous;
      directory.deleteSync(recursive: true);
    });
    final data = UChapDataPreload(null, null, null, true, null, 0, null, 0);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          availableMangaUpscaleModesProviderGlitch.overrideWith(
            (ref) => MangaUpscaleModeGlitch.local,
          ),
          mangaUpscaleProviderGlitch.overrideWith(TestSetting.new),
          for (final option in UpscaleOptionGlitch.values)
            upscaleOptionProviderGlitch(option)
                .overrideWith(() => TestOption(option)),
        ],
        child: MaterialApp(
          home: Center(
            child: SizedBox(
              width: 400,
              height: 600,
              child: ListView(
                children: [
                  MangaUpscaleGlitch(
                    data: data,
                    image: const AssetImage('unused'),
                    builder: (_, _, _) => const SizedBox(
                      key: Key('narrow-page'),
                      width: 100,
                      height: 50,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(tester.getSize(find.byKey(const Key('narrow-page'))).width, 400);
    expect(tester.getTopLeft(find.byKey(const Key('narrow-page'))).dx, 200);
  });
}
