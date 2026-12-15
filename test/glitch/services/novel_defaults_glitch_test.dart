import 'dart:io';

import 'package:mangayomi/glitch/services/live_sync/app_settings_glitch.dart';
import 'package:mangayomi/glitch/modules/more/data_and_storage/providers/glitch_settings_backup_glitch.dart';

import 'package:mangayomi/l10n/l10n_delegates.dart';
import 'package:mangayomi/glitch/modules/reader_common/widgets/tap_layout_row_glitch.dart';

import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:shiori/shiori.dart';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/glitch/modules/more/settings/general/widgets/novel_defaults_tile_glitch.dart';
import 'package:mangayomi/glitch/services/novel_defaults_glitch.dart';

class _MemoryStore extends NovelDefaultsStoreGlitch {
  _MemoryStore(this.initial) : super(() async => Directory.systemTemp);
  final NovelDefaultsConfigGlitch initial;
  final saved = <NovelDefaultsConfigGlitch>[];
  @override
  Future<NovelDefaultsConfigGlitch> load() async => initial;
  @override
  Future<void> save(NovelDefaultsConfigGlitch config) async =>
      saved.add(config);
}

void main() {
  tearDown(
    () => NovelDefaultsGlitch.current = NovelDefaultsConfigGlitch.defaults,
  );

  test('config round-trips and maps to the reader mode', () {
    const on = NovelDefaultsConfigGlitch(
      ltrByDefault: true,
      navigationLayout: 6,
      tappingInversion: 3,
      showNavigationOverlayOnStart: true,
      ttsAutoNext: true,
      ttsNextDelaySeconds: 10,
      ttsBackground: true,
    );
    expect(NovelDefaultsConfigGlitch.fromJson(on.toJson()), on);
    expect(on.toJson()['tts_background'], isTrue);
    expect(NovelDefaultsConfigGlitch.defaults.ttsBackground, isFalse);
    expect(
      NovelDefaultsConfigGlitch.fromJson({}),
      NovelDefaultsConfigGlitch.defaults,
    );
    expect(
      NovelDefaultsConfigGlitch.fromJson({'skip_chapter_page': true})
          .skipChapterPage,
      isTrue,
    );
    expect(NovelDefaultsConfigGlitch.defaults.skipChapterPage, isFalse);
    expect(NovelDefaultsConfigGlitch.defaults.paragraphSpacing, 8);
    expect(NovelDefaultsConfigGlitch.defaults.ttsAutoNext, isFalse);
    expect(NovelDefaultsConfigGlitch.defaults.ttsNextDelaySeconds, 0);
    for (final bad in [-1, 11, 3.5, '3']) {
      expect(
        NovelDefaultsConfigGlitch.fromJson({'tts_next_delay_seconds': bad})
            .ttsNextDelaySeconds,
        0,
      );
    }
    expect(
      NovelDefaultsConfigGlitch.fromJson({'paragraph_spacing': 20})
          .paragraphSpacing,
      20,
    );
    for (final bad in [-1, 41, 8.5, '8']) {
      expect(
        NovelDefaultsConfigGlitch.fromJson({'paragraph_spacing': bad})
            .paragraphSpacing,
        8,
      );
    }
    expect(
      NovelDefaultsConfigGlitch.fromJson({'ltr_by_default': 'yes'})
          .ltrByDefault,
      false,
    );
    expect(on.readerMode, ReaderMode.ltr);
    expect(
      NovelDefaultsConfigGlitch.defaults.readerMode,
      ReaderMode.verticalContinuous,
    );
  });

  test('TTS settings use the novel backup and validated LiveSync group', () {
    expect(
      glitchBackupFilesGlitch,
      contains(NovelDefaultsStoreGlitch.fileName),
    );
    const toggle = 'client.novel_tts_auto_next';
    const delay = 'client.novel_tts_next_delay_seconds';
    expect(liveSyncSettingGroupGlitch(toggle), 'novel_reader_settings');
    expect(liveSyncSettingGroupGlitch(delay), 'novel_reader_settings');
    expect(validLiveSyncSettingGlitch(toggle, true), isTrue);
    expect(validLiveSyncSettingGlitch(toggle, 'true'), isFalse);
    for (final seconds in [0, 3, 10]) {
      expect(validLiveSyncSettingGlitch(delay, seconds), isTrue);
    }
    for (final invalid in [-1, 11, 1.5, '3', null]) {
      expect(validLiveSyncSettingGlitch(delay, invalid), isFalse);
    }
  });

  test(
    'store round-trips through the file and tolerates a broken file',
    () async {
      final dir = await Directory.systemTemp.createTemp(
        'novel-defaults-glitch',
      );
      addTearDown(() => dir.delete(recursive: true));
      final store = NovelDefaultsStoreGlitch(() async => dir);
      expect(await store.load(), NovelDefaultsConfigGlitch.defaults);
      const saved = NovelDefaultsConfigGlitch(
        ltrByDefault: true,
        ttsAutoNext: true,
        ttsNextDelaySeconds: 10,
      );
      await store.save(saved);
      expect(await store.load(), saved);
      expect((await store.load()).ltrByDefault, true);
      await File('${dir.path}/${NovelDefaultsStoreGlitch.fileName}')
          .writeAsString('{');
      expect(await store.load(), NovelDefaultsConfigGlitch.defaults);
    },
  );

  test(
    'invalid tap preferences fall back without losing the reading default',
    () {
      for (final invalid in [null, '2', 1.5, -2, 7]) {
        final config = NovelDefaultsConfigGlitch.fromJson({
          'ltr_by_default': true,
          'navigation_layout': invalid,
          'tapping_inversion': invalid,
        });
        expect(config.navigationLayout, 0);
        expect(config.tappingInversion, 0);
        expect(config.ltrByDefault, true);
      }
    },
  );

  test(
    'queued changes preserve every field and reject out-of-range values',
    () async {
      final store = _MemoryStore(NovelDefaultsConfigGlitch.defaults);
      final container = ProviderContainer(
        overrides: [
          novelDefaultsGlitchProvider.overrideWith(
            () => NovelDefaultsNotifierGlitch(store),
          ),
        ],
      );
      addTearDown(container.dispose);
      final notifier = container.read(novelDefaultsGlitchProvider.notifier);
      await Future.wait([
        notifier.setNavigationLayout(6),
        notifier.setTappingInversion(3),
        notifier.setLtrByDefault(true),
      ]);
      expect(
        store.saved.last,
        const NovelDefaultsConfigGlitch(
          ltrByDefault: true,
          navigationLayout: 6,
          tappingInversion: 3,
        ),
      );
      expect(() => notifier.setNavigationLayout(7), throwsRangeError);
      expect(() => notifier.setNavigationLayout(5), throwsArgumentError);
      expect(() => notifier.setTappingInversion(-1), throwsRangeError);
      expect(() => notifier.setTtsNextDelaySeconds(11), throwsRangeError);
      expect(store.saved.length, 3);
    },
  );

  test('removed novel layouts migrate to the manga default', () {
    for (final old in [-1, 5]) {
      final config = NovelDefaultsConfigGlitch.fromJson({
        'navigation_layout': old,
        'ltr_by_default': true,
        'tapping_inversion': 3,
      });
      expect(config.navigationLayout, 0);
      expect(config.ltrByDefault, true);
      expect(config.tappingInversion, 3);
    }
  });

  test('startup load feeds the synchronous reader default', () async {
    expect(novelDefaultReaderModeGlitch(), ReaderMode.verticalContinuous);
    await NovelDefaultsGlitch.load(
      _MemoryStore(const NovelDefaultsConfigGlitch(ltrByDefault: true)),
    );
    expect(novelDefaultReaderModeGlitch(), ReaderMode.ltr);
  });

  testWidgets('switch saves and updates the reader default immediately', (
    tester,
  ) async {
    final store = _MemoryStore(NovelDefaultsConfigGlitch.defaults);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          novelDefaultsGlitchProvider.overrideWith(
            () => NovelDefaultsNotifierGlitch(store),
          ),
        ],
        child: const MaterialApp(
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: NovelDefaultsTilesGlitch()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Left to right by default'), findsOneWidget);
    await tester.tap(
      find.descendant(
        of: find.byKey(const ValueKey('glitch-novel-ltr-default')),
        matching: find.byType(SwitchListTile),
      ),
    );
    await tester.pumpAndSettle();
    expect(store.saved.single.ltrByDefault, true);
    expect(novelDefaultReaderModeGlitch(), ReaderMode.ltr);
    expect(
      find.byKey(const ValueKey('glitch-novel-tap-inversion')),
      findsOneWidget,
    );
    final layoutRow = tester.widget<ShioriValueRow<int>>(
      find.descendant(
        of: find.byType(TapLayoutRowGlitch),
        matching: find.byType(ShioriValueRow<int>),
      ),
    );
    expect(layoutRow.options.map((o) => o.value), [0, 1, 2, 3, 4, 6]);
    await tester.tap(find.text('Navigation layout'));
    await tester.pumpAndSettle();
    expect(find.text('Disabled'), findsNothing);
    await tester.tap(find.text('Both edges'));
    await tester.pumpAndSettle();
    expect(store.saved.last.navigationLayout, 6);
    expect(
      find.byKey(const ValueKey('glitch-novel-tap-inversion')),
      findsOneWidget,
    );
    final row = tester.widget<ShioriValueRow<int>>(
      find.byKey(const ValueKey('glitch-novel-tap-inversion')),
    );
    row.onChanged!(3);
    await tester.pumpAndSettle();
    expect(store.saved.last.tappingInversion, 3);
    expect(store.saved.last.ltrByDefault, true);
    expect(
      tester
          .widget<SwitchListTile>(
            find.descendant(
              of: find.byKey(const ValueKey('glitch-novel-ltr-default')),
              matching: find.byType(SwitchListTile),
            ),
          )
          .value,
      true,
    );
    await tester.tap(
      find.descendant(
        of: find.byKey(const ValueKey('glitch-novel-navigation-overlay')),
        matching: find.byType(SwitchListTile),
      ),
    );
    await tester.pumpAndSettle();
    expect(store.saved.last.showNavigationOverlayOnStart, true);
    expect(store.saved.last.navigationLayout, 6);
    expect(store.saved.last.tappingInversion, 3);
  });
}
