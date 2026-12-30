import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/glitch/modules/anime/video_enhance_tiles_glitch.dart';
import 'package:mangayomi/glitch/modules/anime/video_enhance_glitch.dart';
import 'package:mangayomi/glitch/modules/widgets/cast_glitch.dart';
import 'package:mangayomi/glitch/services/reader_keys_glitch.dart';
import 'package:mangayomi/glitch/services/translate/ai_api_glitch.dart';
import 'package:mangayomi/glitch/services/upscale/model_store_glitch.dart';
import 'package:mangayomi/glitch/services/upscale/remote_upscale_glitch.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:mangayomi/glitch/services/http/sni_fragment_glitch.dart';
import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/l10n/l10n_delegates.dart';
import 'package:mangayomi/main.dart' as app;
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/modules/browse/sources/sources_screen.dart';
import 'package:mangayomi/modules/more/about/about_screen.dart';
import 'package:mangayomi/modules/more/settings/downloads/providers/downloads_state_provider.dart';
import 'package:mangayomi/providers/storage_provider.dart';
import 'package:mangayomi/router/router.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shiori/shiori.dart';

class _Paths extends PathProviderPlatform {
  _Paths(this.path);
  final String path;
  @override
  Future<String?> getApplicationSupportPath() async => path;
  @override
  Future<String?> getApplicationDocumentsPath() async => path;
}

class _SavedAssistant extends RemoteUpscaleConfigNotifierGlitch {
  @override
  Future<RemoteUpscaleConfigGlitch> build() async =>
      const RemoteUpscaleConfigGlitch(
        url: 'https://assistant.invalid',
        token: 'fixture-secret',
      );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => Isar.initializeIsarCore(download: true));
  late Directory dir;
  late ProviderContainer container;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('settings-navigation-');
    app.isar = await StorageProvider().initDB(dir.path);
    final store = SniFragmentConfigStore(() async => dir);
    await store.save(
      const SniFragmentConfig(enabled: true, fragments: 6),
      strict: true,
    );
    container = ProviderContainer(
      overrides: [
        installedUpscaleModelsProviderGlitch.overrideWith((ref) async => {1}),
        remoteUpscaleConfigProviderGlitch.overrideWith(_SavedAssistant.new),
        for (final type in ItemType.values)
          getSourcesStreamProvider(type).overrideWith((_) => Stream.value([])),
        sniFragmentConfigProvider.overrideWith(
          () => SniFragmentConfigNotifier(store: store),
        ),
      ],
    );
    await container.read(sniFragmentConfigProvider.notifier).ready;
    addTearDown(() async {
      container.dispose();
      await app.isar.close(deleteFromDisk: true);
      await dir.delete(recursive: true);
    });
  });

  Future<GoRouter> openSettings(WidgetTester tester) async {
    final router = container.read(routerProvider);
    addTearDown(router.dispose);
    router.go('/settings');
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(
          routerConfig: router,
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('en'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return router;
  }

  Future<void> openRow(WidgetTester tester, String title) async {
    final row = find.text(title);
    await tester.ensureVisible(row);
    await tester.pumpAndSettle();
    await tester.tap(row);
    await tester.pumpAndSettle();
  }

  for (final tv in [false, true]) {
    testWidgets('settings ends at AI and About remains reachable (TV: $tv)', (
      tester,
    ) async {
      debugIsTvOverride = tv;
      addTearDown(() => debugIsTvOverride = null);
      PackageInfo.setMockInitialValues(
        appName: 'Mangayomi',
        packageName: 'me.espr.mangayomi',
        version: '0.9.690',
        buildNumber: '13443',
        buildSignature: '',
      );
      final router = await openSettings(tester);
      expect(find.text('About'), findsNothing);
      final groups = tester.widgetList<ShioriSettingsGroup>(
        find.byType(ShioriSettingsGroup),
      );
      expect(groups.map((group) => group.title), [
        'App',
        'Reading and watching',
        'Sources and services',
        'AI',
      ]);
      expect(find.byType(Divider), findsNothing);
      if (tv) {
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
      } else {
        await openRow(tester, 'General');
      }
      expect(find.widgetWithText(AppBar, 'General'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await openRow(tester, 'Glitch Assistant');
      expect(find.widgetWithText(AppBar, 'Glitch Assistant'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      router.go('/about');
      await tester.pumpAndSettle();
      expect(find.byType(AboutScreen), findsOneWidget);
      expect(find.text('Open source licenses'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });
  }

  test(
    'Android uses legacy volume buttons only until a Glitch value exists',
    () async {
      ReaderVolumeKeyChannelGlitch.supportedOverride = true;
      addTearDown(() => ReaderVolumeKeyChannelGlitch.supportedOverride = null);
      await settingsRepository.update((s) {
        s.volumeKeysPaging = true;
        s.volumeKeysInverted = true;
      });
      final store = ReaderKeysConfigStoreGlitch(() async => dir);
      expect(
        await store.load(),
        const ReaderKeysConfigGlitch(volumeKeys: true, invertVolumeKeys: true),
      );
      await store.save(ReaderKeysConfigGlitch.defaults);
      expect(
        await ReaderKeysConfigStoreGlitch(() async => dir).load(),
        ReaderKeysConfigGlitch.defaults,
      );
      expect(settingsRepository.current.volumeKeysPaging, isTrue);
      expect(settingsRepository.current.volumeKeysInverted, isTrue);
      await settingsRepository.update((s) {
        s.volumeKeysPaging = false;
        s.volumeKeysInverted = false;
      });
      const custom = ReaderKeysConfigGlitch(
        volumeKeys: true,
        invertVolumeKeys: true,
        scrollPixels: 525,
      );
      await store.save(custom);
      expect(await ReaderKeysConfigStoreGlitch(() async => dir).load(), custom);
    },
  );

  testWidgets('network rows share General, saved values and old links', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(760, 2400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final router = await openSettings(tester);
    await openRow(tester, 'General');
    for (final title in [
      'DNS-over-HTTPS (DoH)',
      'Default user agent',
      'Cloudflare bypass proxy',
      'SNI fragmentation',
      'Ignore certificate errors',
      'WireGuard',
      'Exit node per extension',
    ]) {
      expect(find.text(title), findsOneWidget, reason: title);
    }
    expect(
      tester
          .widget<ShioriSwitchRow>(
            find.widgetWithText(ShioriSwitchRow, 'SNI fragmentation'),
          )
          .value,
      isTrue,
    );
    expect(
      tester
          .widget<ShioriSwitchRow>(
            find.widgetWithText(ShioriSwitchRow, 'Ignore certificate errors'),
          )
          .value,
      isFalse,
    );
    for (final title in ['WireGuard', 'Exit node per extension']) {
      await openRow(tester, title);
      expect(find.widgetWithText(AppBar, title), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('SNI fragmentation'), findsOneWidget);
    }
    router.go('/glitch');
    await tester.pumpAndSettle();
    expect(find.text('Network'), findsNothing);
    router.push('/glitchSection', extra: 'network');
    await tester.pumpAndSettle();
    expect(find.text('SNI fragmentation'), findsOneWidget);
    expect(container.read(sniFragmentConfigProvider).fragments, 6);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'Upscale opens both reader and player settings from the main list',
    (tester) async {
      final router = await openSettings(tester);
      final upscale = find.text('Upscale');
      expect(upscale, findsOneWidget);
      final group = tester.widget<ShioriSettingsGroup>(
        find.ancestor(of: upscale, matching: find.byType(ShioriSettingsGroup)),
      );
      expect(group.title, 'Reading and watching');
      await openRow(tester, 'Upscale');
      for (final title in ['Manga', 'Anime']) {
        await openRow(tester, title);
        expect(find.widgetWithText(AppBar, title), findsOneWidget);
        await tester.pageBack();
        await tester.pumpAndSettle();
      }
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('Settings'), findsOneWidget);
      router.go('/glitch');
      await tester.pumpAndSettle();
      expect(find.text('Upscale'), findsNothing);
      expect(find.text('Model settings'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'reading and playback settings keep global controls and old links',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(760, 3200));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final router = await openSettings(tester);
      await openRow(tester, 'Reader');
      await openRow(tester, 'Reading mode');
      expect(
        find.byKey(const ValueKey('glitch-manga-skip-chapter-page')),
        findsOneWidget,
      );
      expect(
        find.text('Webtoon and vertical side margins when unfolded'),
        findsOneWidget,
      );
      expect(
        find.text('Always show system bars'),
        Platform.isAndroid ? findsOneWidget : findsNothing,
      );
      await tester.pageBack();
      await tester.pumpAndSettle();
      ReaderVolumeKeyChannelGlitch.supportedOverride = true;
      addTearDown(() => ReaderVolumeKeyChannelGlitch.supportedOverride = null);
      await openRow(tester, 'Navigation layout');
      expect(
        find.byKey(const ValueKey('glitch-back-dead-zone')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('glitch-reader-keys-volume')),
        findsOneWidget,
      );
      expect(find.text('Turn pages with the volume buttons'), findsNothing);
      expect(find.text('Invert the volume buttons'), findsNothing);
      router.go('/settings');
      await tester.pumpAndSettle();
      await openRow(tester, 'Player');
      await openRow(tester, 'Internal player');
      expect(
        tester
            .widget<VideoEnhanceTileGlitch>(find.byType(VideoEnhanceTileGlitch))
            .option,
        VideoEnhanceGlitch.overlay,
      );
      expect(find.byType(VideoUpscaleTilesGlitch), findsNothing);
      expect(find.byType(VideoEnhanceSectionGlitch), findsNothing);
      expect(find.text('Show controls on click'), findsOneWidget);
      expect(find.text('Arrow key seek interval'), findsOneWidget);
      expect(find.byKey(const ValueKey('glitch-seek-hide')), findsOneWidget);
      router.go('/settings');
      await tester.pumpAndSettle();
      const channel = MethodChannel('flutter_tts');
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        channel,
        (call) async => call.method == 'getLanguages' ? <String>[] : 1,
      );
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      await openRow(tester, 'Novel reader');
      for (final key in [
        'glitch-custom-fonts',
        'glitch-novel-tap-layout',
        'glitch-novel-tap-inversion',
        'glitch-novel-navigation-overlay',
        'glitch-novel-ltr-default',
        'glitch-novel-skip-chapter-page',
        'glitch-novel-paragraph-spacing',
      ]) {
        expect(find.byKey(ValueKey(key)), findsOneWidget, reason: key);
      }
      await openRow(tester, 'General');
      expect(find.text('Remove extra paragraph spacing'), findsNothing);
      if (!Platform.isLinux) await openRow(tester, 'Text-to-Speech');
      for (final key in [
        'glitch-novel-tts-auto-next',
        'glitch-novel-tts-next-delay',
        'glitch-novel-tts-background',
      ]) {
        expect(find.byKey(ValueKey(key)), findsOneWidget, reason: key);
      }
      router.go('/glitch');
      await tester.pumpAndSettle();
      for (final entry in {
        'reader': 'Reader',
        'player': 'Internal player',
        'novel': 'Novel reader',
      }.entries) {
        expect(
          find.byKey(ValueKey('glitch-section-${entry.key}')),
          findsNothing,
        );
        router.push('/glitchSection', extra: entry.key);
        await tester.pumpAndSettle();
        expect(find.widgetWithText(AppBar, entry.value), findsOneWidget);
        await tester.pageBack();
        await tester.pumpAndSettle();
        expect(find.widgetWithText(AppBar, 'General'), findsOneWidget);
      }
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('Downloads keeps one manga count, old links and saved values', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(760, 2900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final previous = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _Paths(dir.path);
    addTearDown(() => PathProviderPlatform.instance = previous);
    final router = await openSettings(tester);
    await openRow(tester, 'Downloads');
    const manga = 'Download ahead while reading manga';
    final l = AppLocalizations.of(tester.element(find.text(manga)))!;
    for (final title in [
      'Downloaded works',
      manga,
      'Download ahead while reading novels',
      'Download ahead while watching anime',
      'Delegate downloads to Glitch Assistant',
      l.download_location,
      l.download_ahead_subtitle,
      l.download_new_chapters,
    ]) {
      expect(find.text(title), findsOneWidget, reason: title);
    }
    expect(find.text(l.download_ahead), findsNothing);
    await openRow(tester, manga);
    await tester.enterText(find.byType(TextFormField), '37');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('37'), findsOneWidget);
    expect(find.text(l.download_ahead_subtitle), findsNothing);
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump();
    expect(settingsRepository.current.downloadAheadWhileReading, 37);
    await tester.tap(find.text('Downloaded works'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    for (
      var i = 0;
      i < 100 && find.byType(ShioriLoading).evaluate().isNotEmpty;
      i++
    ) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
      await tester.pump();
    }
    expect(find.byType(ShioriLoading), findsNothing);
    final works = find.widgetWithText(AppBar, 'Downloaded works');
    expect(
      GoRouterState.of(tester.element(works)).uri.path,
      '/glitchDownloads',
    );
    await tester.pageBack();
    await tester.pumpAndSettle();
    router.go('/glitch');
    await tester.pumpAndSettle();
    expect(find.text('Downloads'), findsNothing);
    container.invalidate(downloadAheadWhileReadingStateProvider);
    settingsRepository.invalidate();
    router.push('/glitchSection', extra: 'downloads');
    await tester.pumpAndSettle();
    expect(find.text(manga), findsOneWidget);
    expect(find.text('37'), findsOneWidget);
    expect(find.text('${dir.path}/Mangayomi/downloads'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.widgetWithText(AppBar, 'General'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('AI opens each existing screen once, in order', (tester) async {
    for (final name in aiApiProvidersGlitch) {
      aiApiPresetKeyGlitch(name);
    }
    addTearDown(() => aiApiPresetKeyGlitch(null));
    final router = await openSettings(tester);
    const entries = {
      'AI keys': 'AI API',
      'Models': 'Model settings',
      'Translation': 'Translation',
      'Glitch Assistant': 'Glitch Assistant',
    };
    var previous = 0.0;
    for (final title in entries.keys) {
      final row = find.text(title);
      expect(row, findsOneWidget);
      final group = tester.widget<ShioriSettingsGroup>(
        find.ancestor(of: row, matching: find.byType(ShioriSettingsGroup)),
      );
      expect(group.title, 'AI');
      expect(group.children, hasLength(entries.length));
      final top = tester.getTopLeft(row).dy;
      expect(top, greaterThan(previous));
      previous = top;
    }
    for (final entry in entries.entries) {
      await openRow(tester, entry.key);
      expect(find.widgetWithText(AppBar, entry.value), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('Settings'), findsOneWidget);
    }
    router.go('/glitch');
    await tester.pumpAndSettle();
    for (final title in {...entries.keys, ...entries.values}) {
      expect(find.text(title), findsNothing);
    }
    expect(find.text('Library'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  for (final platform in [TargetPlatform.android, TargetPlatform.linux]) {
    testWidgets('standalone Chromecast and Assistant entries on $platform', (
      tester,
    ) async {
      final router = await openSettings(tester);
      if (platform == TargetPlatform.android) {
        await openRow(tester, 'Chromecast');
        expect(find.byType(CastSettingsTileGlitch), findsOneWidget);
        expect(
          find.byKey(const ValueKey('glitch-cast-assistant')),
          findsOneWidget,
        );
        await tester.pageBack();
        await tester.pumpAndSettle();
      } else {
        expect(find.text('Chromecast'), findsNothing);
      }
      await openRow(tester, 'Glitch Assistant');
      expect(find.text('https://assistant.invalid'), findsOneWidget);
      expect(find.text('fixture-secret'), findsNothing);
      expect(find.text('••••••'), findsOneWidget);
      expect(find.text('Remote settings'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('Settings'), findsOneWidget);
      router.go('/glitch');
      await tester.pumpAndSettle();
      expect(find.text('Glitch Assistant'), findsNothing);
      expect(find.text('Chromecast'), findsNothing);
      expect(find.text('Model settings'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    }, variant: TargetPlatformVariant.only(platform));
  }
}
