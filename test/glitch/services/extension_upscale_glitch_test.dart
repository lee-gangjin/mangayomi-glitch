import 'package:mangayomi/l10n/l10n_delegates.dart';

import 'dart:io';

import 'package:mangayomi/glitch/services/live_sync/glitch_options_glitch.dart';

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flex_color_scheme/flex_color_scheme.dart';
import 'package:mangayomi/glitch/modules/browse/extension/extension_reading_tile_glitch.dart';
import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:shiori/shiori.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/glitch/providers/video_enhance_glitch.dart';
import 'package:mangayomi/glitch/modules/anime/video_enhance_tiles_glitch.dart';
import 'package:mangayomi/glitch/services/upscale/upscale_glitch.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

class _Paths extends PathProviderPlatform {
  _Paths(this.directory);
  final Directory directory;
  @override
  Future<String?> getApplicationSupportPath() async => directory.path;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  late PathProviderPlatform previous;
  late ProviderContainer container;
  setUp(() async {
    directory = await Directory.systemTemp.createTemp('extension-upscale');
    previous = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _Paths(directory);
    container = ProviderContainer(
      overrides: [
        videoUpscaleChoicesProviderGlitch.overrideWithValue(
          VideoUpscaleModeGlitch.choices(.windows),
        ),
        availableMangaUpscaleModesProviderGlitch.overrideWith(
          (ref) => MangaUpscaleModeGlitch.local,
        ),
        mangaUpscaleSourceProviderGlitch.overrideWith(
          (ref, id) => id == 1 ? 42 : 43,
        ),
      ],
    );
  });
  tearDown(() async {
    container.dispose();
    PathProviderPlatform.instance = previous;
    await directory.delete(recursive: true);
  });

  test(
    'legacy upscale and interpolation do not change device choices',
    () async {
      await container
          .read(videoInterpolationModeProviderGlitch.notifier)
          .set(VideoInterpolationModeGlitch.vtFrameInterpolation);
      await container
          .read(videoUpscaleModeProviderGlitch.notifier)
          .set(VideoUpscaleModeGlitch.anime4k);
      await container
          .read(extensionMangaUpscaleProviderGlitch.notifier)
          .replaceModes({42: MangaUpscaleModeGlitch.remote});
      await container
          .read(extensionVideoUpscaleProviderGlitch.notifier)
          .replaceModes({43: VideoUpscaleModeGlitch.metalFx});
      await container.read(
        Provider(
          (ref) => applyLiveSyncGlitchOptionsGlitch(
            ref,
            (key) => {
              'video_enhance': {
                'interpolation': 'off',
                'upscale': 'off',
                'overlay': true,
              },
              'extension_upscale': {
                'manga': {'42': 'off'},
                'video': {'43': 'off'},
              },
            }[key],
          ),
        ),
      );
      expect(
        await container.read(videoInterpolationModeProviderGlitch.future),
        VideoInterpolationModeGlitch.vtFrameInterpolation,
      );
      expect(
        await container.read(videoUpscaleModeProviderGlitch.future),
        VideoUpscaleModeGlitch.anime4k,
      );
      expect(await container.read(extensionMangaUpscaleProviderGlitch.future), {
        42: MangaUpscaleModeGlitch.remote,
      });
      expect(await container.read(extensionVideoUpscaleProviderGlitch.future), {
        43: VideoUpscaleModeGlitch.metalFx,
      });
      expect(
        await container.read(
          videoEnhanceProviderGlitch(VideoEnhanceGlitch.overlay).future,
        ),
        true,
      );
      final wire = container.read(
        Provider((ref) => liveSyncGlitchOptionsGlitch(ref)),
      );
      expect(wire, isNot(contains('extension_upscale')));
      expect(wire, isNot(contains('video_enhance')));
      expect(wire, isNot(contains('upscale_options')));
      expect(wire, isNot(contains('download_upscale')));
    },
  );

  testWidgets(
    'player hides extension choices and preserves their saved values',
    (tester) async {
      await tester.runAsync(() async {
        final settings = container.read(
          extensionVideoUpscaleProviderGlitch.notifier,
        );
        await container
            .read(videoUpscaleModeProviderGlitch.notifier)
            .set(VideoUpscaleModeGlitch.off);
        await settings.replaceModes({
          42: VideoUpscaleModeGlitch.anime4k,
          43: VideoUpscaleModeGlitch.artcnn,
        });
      });
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: buildShioriTheme(
              brightness: Brightness.dark,
              colors: FlexColor.schemesList[2].dark,
              tintSurfaces: false,
              blendLevel: 10,
              density: ShioriDensity.phone,
            ),
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('en'),
            home: const Scaffold(body: VideoUpscaleTilesGlitch(inPlayer: true)),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Upscale'), findsOneWidget);
      expect(find.text('Default upscale'), findsNothing);
      expect(find.text('Extension default upscale'), findsNothing);
      expect(find.byType(ShioriValueRow<String>), findsNothing);
      expect(
        container.read(effectiveVideoUpscaleProviderGlitch(42)).requireValue,
        VideoUpscaleModeGlitch.anime4k,
      );
      expect(
        container.read(effectiveVideoUpscaleProviderGlitch(43)).requireValue,
        VideoUpscaleModeGlitch.artcnn,
      );
      expect(
        container.read(videoUpscaleModeProviderGlitch).requireValue,
        VideoUpscaleModeGlitch.off,
      );
      expect(find.text('Anime4K'), findsNothing);
    },
  );

  for (final type in [ItemType.manga, ItemType.anime]) {
    testWidgets('extension detail exposes and saves upscale for $type', (
      tester,
    ) async {
      await tester.runAsync(() async {
        await container.read(extensionMangaUpscaleProviderGlitch.future);
        await container.read(extensionVideoUpscaleProviderGlitch.future);
      });
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: buildShioriTheme(
              brightness: Brightness.dark,
              colors: FlexColor.schemesList[2].dark,
              tintSurfaces: false,
              blendLevel: 10,
              density: ShioriDensity.phone,
            ),
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('en'),
            home: Scaffold(
              body: ExtensionReadingTileGlitch(
                source: Source(id: 42)..itemType = type,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Extension default upscale'), findsOneWidget);
      expect(
        find.text('Extension default reading mode'),
        type == ItemType.manga ? findsOneWidget : findsNothing,
      );
      final row = tester.widget<ShioriValueRow<String>>(
        find.byType(ShioriValueRow<String>).first,
      );
      expect(row.value, 'default');
      expect(
        row.options.map((option) => option.value),
        containsAll(['default', 'off', 'anime4k']),
      );
      expect(
        row.options.map((option) => option.value),
        type == ItemType.manga ? contains('remote') : isNot(contains('remote')),
      );
      await tester.runAsync(() async {
        final saved = Completer<void>();
        if (type == ItemType.manga) {
          container.listen(extensionMangaUpscaleProviderGlitch, (_, next) {
            if (next.asData?.value[42] == MangaUpscaleModeGlitch.off &&
                !saved.isCompleted) {
              saved.complete();
            }
          });
        } else {
          container.listen(extensionVideoUpscaleProviderGlitch, (_, next) {
            if (next.asData?.value[42] == VideoUpscaleModeGlitch.off &&
                !saved.isCompleted) {
              saved.complete();
            }
          });
        }
        row.onChanged!('off');
        await saved.future.timeout(const Duration(seconds: 5));
      });
      await tester.pumpAndSettle();
      expect(find.text('Off'), findsOneWidget);
    });
  }

  test('concurrent extension settings persist, reset inherits, invalid entries are ignored', () async {
    final notifier = container.read(
      extensionMangaUpscaleProviderGlitch.notifier,
    );
    await Future.wait([
      notifier.setMode(42, MangaUpscaleModeGlitch.anime4k),
      notifier.setMode(43, MangaUpscaleModeGlitch.off),
    ]);
    container.invalidate(extensionMangaUpscaleProviderGlitch);
    expect(await container.read(extensionMangaUpscaleProviderGlitch.future), {
      42: MangaUpscaleModeGlitch.anime4k,
      43: MangaUpscaleModeGlitch.off,
    });
    await container
        .read(extensionMangaUpscaleProviderGlitch.notifier)
        .setMode(42, null);
    container.invalidate(extensionMangaUpscaleProviderGlitch);
    expect(await container.read(extensionMangaUpscaleProviderGlitch.future), {
      43: MangaUpscaleModeGlitch.off,
    });
    await File('${directory.path}/glitch_extension_manga_upscale.json')
        .writeAsString('{"42":"invalid","43":"off","bad":"anime4k"}');
    container.invalidate(extensionMangaUpscaleProviderGlitch);
    expect(await container.read(extensionMangaUpscaleProviderGlitch.future), {
      43: MangaUpscaleModeGlitch.off,
    });
  });

  test(
    'restore mode persists with extension overrides and inheritance',
    () async {
      await container.read(videoUpscaleModeProviderGlitch.future);
      await container.read(extensionVideoUpscaleProviderGlitch.future);
      await container
          .read(videoUpscaleModeProviderGlitch.notifier)
          .set(VideoUpscaleModeGlitch.anime4kRestore);
      container.invalidate(videoUpscaleModeProviderGlitch);
      expect(
        await container.read(videoUpscaleModeProviderGlitch.future),
        VideoUpscaleModeGlitch.anime4kRestore,
      );
      expect(
        container.read(effectiveVideoUpscaleProviderGlitch(42)).requireValue,
        VideoUpscaleModeGlitch.anime4kRestore,
      );
      final extensions = container.read(
        extensionVideoUpscaleProviderGlitch.notifier,
      );
      await extensions.setMode(42, VideoUpscaleModeGlitch.off);
      expect(
        container.read(effectiveVideoUpscaleProviderGlitch(42)).requireValue,
        VideoUpscaleModeGlitch.off,
      );
      await extensions.setMode(42, VideoUpscaleModeGlitch.anime4kRestore);
      container.invalidate(extensionVideoUpscaleProviderGlitch);
      expect(
        (await container.read(extensionVideoUpscaleProviderGlitch.future))[42],
        VideoUpscaleModeGlitch.anime4kRestore,
      );
      await container
          .read(extensionVideoUpscaleProviderGlitch.notifier)
          .setMode(42, null);
      await container
          .read(videoUpscaleModeProviderGlitch.notifier)
          .set(VideoUpscaleModeGlitch.anime4k);
      expect(
        container.read(effectiveVideoUpscaleProviderGlitch(42)).requireValue,
        VideoUpscaleModeGlitch.anime4k,
      );
    },
  );

  test('queued replacement owns its input snapshot', () async {
    final notifier = container.read(
      extensionVideoUpscaleProviderGlitch.notifier,
    );
    final modes = {42: VideoUpscaleModeGlitch.anime4k};
    final pending = notifier.replaceModes(modes);
    modes.clear();
    await pending;
    container.invalidate(extensionVideoUpscaleProviderGlitch);
    expect(await container.read(extensionVideoUpscaleProviderGlitch.future), {
      42: VideoUpscaleModeGlitch.anime4k,
    });
  });

  test('failed atomic save preserves state and later writes recover', () async {
    final notifier = container.read(
      extensionVideoUpscaleProviderGlitch.notifier,
    );
    await notifier.setMode(42, VideoUpscaleModeGlitch.anime4k);
    final obstruction = Directory(
      '${directory.path}/glitch_extension_video_upscale.json.tmp',
    );
    await obstruction.create();
    await expectLater(
      notifier.setMode(42, VideoUpscaleModeGlitch.off),
      throwsA(isA<FileSystemException>()),
    );
    expect(
      container.read(extensionVideoUpscaleProviderGlitch).requireValue[42],
      VideoUpscaleModeGlitch.anime4k,
    );
    await obstruction.delete();
    await notifier.setMode(43, VideoUpscaleModeGlitch.videoToolbox);
    container.invalidate(extensionVideoUpscaleProviderGlitch);
    expect(await container.read(extensionVideoUpscaleProviderGlitch.future), {
      42: VideoUpscaleModeGlitch.anime4k,
      43: VideoUpscaleModeGlitch.videoToolbox,
    });
  });

  test(
    'manga priority is title, extension, global including explicit off',
    () async {
      await container
          .read(mangaUpscaleProviderGlitch.notifier)
          .set(MangaUpscaleModeGlitch.waifu2x);
      await container
          .read(extensionMangaUpscaleProviderGlitch.notifier)
          .setMode(42, MangaUpscaleModeGlitch.anime4k);
      await container.read(mangaUpscaleOverrideProviderGlitch(1).future);
      await container.read(mangaUpscaleOverrideProviderGlitch(2).future);
      expect(
        container.read(effectiveMangaUpscaleProviderGlitch(1)).requireValue,
        MangaUpscaleModeGlitch.anime4k,
      );
      expect(
        container.read(effectiveMangaUpscaleProviderGlitch(2)).requireValue,
        MangaUpscaleModeGlitch.waifu2x,
      );
      await container
          .read(mangaUpscaleOverrideProviderGlitch(1).notifier)
          .set(MangaUpscaleModeGlitch.off);
      expect(
        container.read(effectiveMangaUpscaleProviderGlitch(1)).requireValue,
        MangaUpscaleModeGlitch.off,
      );
      await container
          .read(mangaUpscaleOverrideProviderGlitch(1).notifier)
          .set(null);
      expect(
        container.read(effectiveMangaUpscaleProviderGlitch(1)).requireValue,
        MangaUpscaleModeGlitch.anime4k,
      );
      await container
          .read(extensionMangaUpscaleProviderGlitch.notifier)
          .setMode(42, MangaUpscaleModeGlitch.off);
      expect(
        container.read(effectiveMangaUpscaleProviderGlitch(1)).requireValue,
        MangaUpscaleModeGlitch.off,
      );
      await container
          .read(extensionMangaUpscaleProviderGlitch.notifier)
          .setMode(42, null);
      expect(
        container.read(effectiveMangaUpscaleProviderGlitch(1)).requireValue,
        MangaUpscaleModeGlitch.waifu2x,
      );
      expect(
        container.read(effectiveMangaUpscaleProviderGlitch(null)).requireValue,
        MangaUpscaleModeGlitch.waifu2x,
      );
    },
  );

  test('choices that drop the saved value read as off at once, the saved value comes back with the choice', () async {
    final file = File('${directory.path}/${VideoUpscaleModeGlitch.file}');
    final extensions = File(
      '${directory.path}/glitch_extension_video_upscale.json',
    );
    await file.writeAsString('artcnn');
    await extensions.writeAsString('{"42":"artcnn"}');
    var next = true;
    final android = ProviderContainer(
      overrides: [
        videoUpscaleChoicesProviderGlitch.overrideWith(
          (ref) => [
            for (final mode in VideoUpscaleModeGlitch.choices(.android))
              if (next || mode != VideoUpscaleModeGlitch.artcnn) mode,
          ],
        ),
      ],
    );
    addTearDown(android.dispose);
    List<VideoUpscaleModeGlitch> now() => [
      android.read(effectiveVideoUpscaleProviderGlitch(null)).requireValue,
      android.read(effectiveVideoUpscaleProviderGlitch(42)).requireValue,
    ];
    String? planar() => planarHwdecWantedGlitch(
      android.read,
      null,
      VideoPlatformGlitch.android,
    );
    Future<List<VideoUpscaleModeGlitch>> applied() async {
      await android.read(extensionVideoUpscaleProviderGlitch.future);
      await android.read(videoUpscaleModeProviderGlitch.future);
      return now();
    }

    expect(android.read(videoUpscaleChoicesProviderGlitch), [
      VideoUpscaleModeGlitch.off,
      VideoUpscaleModeGlitch.anime4k,
      VideoUpscaleModeGlitch.fsr,
      VideoUpscaleModeGlitch.artcnn,
      VideoUpscaleModeGlitch.anime4kRestore,
    ]);
    expect(await applied(), [
      VideoUpscaleModeGlitch.artcnn,
      VideoUpscaleModeGlitch.artcnn,
    ]);
    expect(
      planarHwdecWantedGlitch(android.read, 42, VideoPlatformGlitch.android),
      'mediacodec-copy',
    );
    next = false;
    android.invalidate(videoUpscaleChoicesProviderGlitch);
    expect(now(), [VideoUpscaleModeGlitch.off, VideoUpscaleModeGlitch.off]);
    expect(planar(), isNull);
    next = true;
    android.invalidate(videoUpscaleChoicesProviderGlitch);
    expect(now(), [
      VideoUpscaleModeGlitch.artcnn,
      VideoUpscaleModeGlitch.artcnn,
    ]);
    expect(planar(), 'mediacodec-copy');
    next = false;
    android.invalidate(videoUpscaleChoicesProviderGlitch);
    expect(android.read(videoUpscaleChoicesProviderGlitch), [
      VideoUpscaleModeGlitch.off,
      VideoUpscaleModeGlitch.anime4k,
      VideoUpscaleModeGlitch.fsr,
      VideoUpscaleModeGlitch.anime4kRestore,
    ]);
    expect(await applied(), [
      VideoUpscaleModeGlitch.off,
      VideoUpscaleModeGlitch.off,
    ]);
    expect(await file.readAsString(), 'artcnn');
    expect(await extensions.readAsString(), '{"42":"artcnn"}');
  });

  test(
    'Linux reads a saved shader upscale again and asks for hardware output',
    () async {
      final linux = ProviderContainer(
        overrides: [
          videoUpscaleChoicesProviderGlitch.overrideWithValue(
            VideoUpscaleModeGlitch.choices(.linux),
          ),
        ],
      );
      addTearDown(linux.dispose);
      final file = File('${directory.path}/${VideoUpscaleModeGlitch.file}');
      await file.writeAsString('anime4k');
      await File('${directory.path}/glitch_extension_video_upscale.json')
          .writeAsString('{"42":"fsr"}');
      await linux.read(videoUpscaleModeProviderGlitch.future);
      await linux.read(extensionVideoUpscaleProviderGlitch.future);
      for (final (id, mode) in [
        (null, VideoUpscaleModeGlitch.anime4k),
        (42, VideoUpscaleModeGlitch.fsr),
      ]) {
        expect(
          linux.read(effectiveVideoUpscaleProviderGlitch(id)).requireValue,
          mode,
        );
        expect(
          shaderUpscaleWantedGlitch(linux.read, id, VideoPlatformGlitch.linux),
          isTrue,
        );
      }
      expect(await file.readAsString(), 'anime4k');
    },
  );

  test('saved ArtCNN follows the default where it is not offered, shader upscale asks for hardware output', () async {
    final container = ProviderContainer(
      overrides: [
        videoUpscaleChoicesProviderGlitch.overrideWithValue(const [
          VideoUpscaleModeGlitch.off,
          VideoUpscaleModeGlitch.anime4k,
          VideoUpscaleModeGlitch.fsr,
        ]),
      ],
    );
    addTearDown(container.dispose);
    final file = File('${directory.path}/${VideoUpscaleModeGlitch.file}');
    await file.writeAsString('artcnn');
    expect(
      await container.read(videoUpscaleModeProviderGlitch.future),
      VideoUpscaleModeGlitch.artcnn,
    );
    expect(
      container.read(effectiveVideoUpscaleProviderGlitch(null)).requireValue,
      VideoUpscaleModeGlitch.off,
    );
    expect(await file.readAsString(), 'artcnn');
    await File('${directory.path}/glitch_extension_video_upscale.json')
        .writeAsString('{"42":"artcnn","43":"anime4k"}');
    container.invalidate(extensionVideoUpscaleProviderGlitch);
    expect(await container.read(extensionVideoUpscaleProviderGlitch.future), {
      42: VideoUpscaleModeGlitch.artcnn,
      43: VideoUpscaleModeGlitch.anime4k,
    });
    expect(
      validLiveSyncGlitchOptionGlitch('extension_upscale', {
        'manga': <String, dynamic>{},
        'video': {'42': 'artcnn'},
      }),
      isTrue,
    );
    expect(
      container.read(effectiveVideoUpscaleProviderGlitch(42)).requireValue,
      VideoUpscaleModeGlitch.off,
    );
    expect(shaderUpscaleWantedGlitch(container.read, 42), isFalse);
    await container
        .read(videoUpscaleModeProviderGlitch.notifier)
        .set(VideoUpscaleModeGlitch.anime4k);
    expect(
      container.read(effectiveVideoUpscaleProviderGlitch(42)).requireValue,
      VideoUpscaleModeGlitch.anime4k,
    );
    expect(shaderUpscaleWantedGlitch(container.read, null), isTrue);
    for (final platform in VideoPlatformGlitch.values) {
      expect(
        shaderUpscaleWantedGlitch(container.read, null, platform),
        platform == VideoPlatformGlitch.apple ||
            platform == VideoPlatformGlitch.linux,
      );
      expect(planarHwdecWantedGlitch(container.read, null, platform), isNull);
    }
    await container
        .read(videoUpscaleModeProviderGlitch.notifier)
        .set(VideoUpscaleModeGlitch.fsr);
    for (final platform in VideoPlatformGlitch.values) {
      expect(
        planarHwdecWantedGlitch(container.read, null, platform),
        platform == VideoPlatformGlitch.android ? 'mediacodec-copy' : null,
      );
    }
    expect(planarHwdecWantedGlitch(container.read, 43, .android), isNull);
  });

  test('video extension overrides global, resets and rejects unsupported modes at playback', () async {
    await container
        .read(videoUpscaleModeProviderGlitch.notifier)
        .set(VideoUpscaleModeGlitch.anime4k);
    final notifier = container.read(
      extensionVideoUpscaleProviderGlitch.notifier,
    );
    await notifier.setMode(42, VideoUpscaleModeGlitch.off);
    expect(
      container.read(effectiveVideoUpscaleProviderGlitch(42)).requireValue,
      VideoUpscaleModeGlitch.off,
    );
    expect(
      container.read(effectiveVideoUpscaleProviderGlitch(43)).requireValue,
      VideoUpscaleModeGlitch.anime4k,
    );
    await notifier.setMode(42, null);
    expect(
      container.read(effectiveVideoUpscaleProviderGlitch(42)).requireValue,
      VideoUpscaleModeGlitch.anime4k,
    );
    await notifier.setMode(42, VideoUpscaleModeGlitch.metalFx);
    expect(
      container.read(effectiveVideoUpscaleProviderGlitch(42)).requireValue,
      VideoUpscaleModeGlitch.anime4k,
    );
    expect(
      container.read(effectiveVideoUpscaleProviderGlitch(null)).requireValue,
      VideoUpscaleModeGlitch.anime4k,
    );
  });
}
