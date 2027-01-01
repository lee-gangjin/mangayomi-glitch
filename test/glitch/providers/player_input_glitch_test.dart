import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';
import 'package:mangayomi/modules/anime/player_input_tiles_glitch.dart';

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/providers/player_input_glitch.dart';
import 'package:mangayomi/modules/anime/utils/mobile_seek_shortcuts_glitch.dart';
import 'package:mangayomi/modules/reader_common/key_bindings.dart';
import 'package:mangayomi/modules/anime/utils/player_shortcuts.dart';
import 'package:mangayomi/l10n/generated/app_localizations_en.dart';

void main() {
  test('click-only controls suppress hover and consume only the click', () {
    for (final clickOnly in [false, true]) {
      final input = PlayerInputGlitch(clickControls: clickOnly);
      var revealed = 0;
      input.revealOnHover(() => revealed++);
      expect(revealed, clickOnly ? 0 : 1);
      revealed = 0;
      expect(input.revealOnClick(() => revealed++), clickOnly);
      expect(revealed, clickOnly ? 1 : 0);
    }
  });

  final originalFile = PlayerInputGlitch.file;
  late Directory directory;
  late File file;
  setUp(() async {
    directory = await Directory.systemTemp.createTemp('player_input_glitch');
    file = File('${directory.path}/settings.json');
    PlayerInputGlitch.file = () async => file;
    PlayerInputGlitch.current = const PlayerInputGlitch();
  });
  tearDown(() async {
    PlayerInputGlitch.file = originalFile;
    PlayerInputGlitch.current = const PlayerInputGlitch();
    await directory.delete(recursive: true);
  });

  test(
    'missing, malformed and invalid settings use compatible defaults',
    () async {
      for (final json in [
        null,
        '{',
        '[]',
        '{"seekSeconds":0}',
        '{"seekSeconds":3601}',
        '{"seekSeconds":-1}',
        '{"seekSeconds":5.0}',
        '{"seekSeconds":"10","clickControls":1}',
      ]) {
        if (json != null) await file.writeAsString(json);
        final value = await PlayerInputGlitch.read();
        expect(value.clickControls, false);
        expect(value.seekSeconds, 5);
      }
    },
  );

  test('queued changes preserve both fields and survive disk reload', () async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final notifier = container.read(playerInputProviderGlitch.notifier);
    await Future.wait([
      notifier.set(clickControls: true),
      notifier.set(seekSeconds: 17),
    ]);
    final restored = await PlayerInputGlitch.read();
    expect(restored.clickControls, true);
    expect(restored.seekSeconds, 17);
    expect(
      container.read(playerInputProviderGlitch).requireValue.seekSeconds,
      17,
    );
  });

  test('failed save leaves active settings intact', () async {
    await PlayerInputGlitch.save(const PlayerInputGlitch(seekSeconds: 10));
    PlayerInputGlitch.file = () async => File('${file.path}/blocked');
    await expectLater(
      PlayerInputGlitch.save(const PlayerInputGlitch(seekSeconds: 30)),
      throwsA(isA<FileSystemException>()),
    );
    expect(PlayerInputGlitch.current.seekSeconds, 10);
    await expectLater(
      PlayerInputGlitch.save(const PlayerInputGlitch(seekSeconds: -1)),
      throwsArgumentError,
    );
  });

  testWidgets('input settings render and save the click toggle', (
    tester,
  ) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    await tester.runAsync(
      () => container.read(playerInputProviderGlitch.future),
    );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          home: Scaffold(body: PlayerInputTilesGlitch()),
        ),
      ),
    );
    expect(find.text('Show controls on click'), findsOneWidget);
    expect(find.text('Arrow key seek interval'), findsOneWidget);
    final toggle = tester.widget<ShioriSwitchRow>(find.byType(ShioriSwitchRow));
    await tester.runAsync(() async {
      toggle.onChanged!(true);
      await container
          .read(playerInputProviderGlitch.notifier)
          .set(seekSeconds: 10);
    });
    await tester.pumpAndSettle();
    expect(
      tester.widget<ShioriSwitchRow>(find.byType(ShioriSwitchRow)).value,
      true,
    );
    expect(find.text('10 s'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('custom interval validates input, submits and cancels', (
    tester,
  ) async {
    final container = ProviderContainer(
      overrides: [
        playerInputProviderGlitch.overrideWith(_MemoryInputGlitch.new),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          home: Scaffold(body: PlayerInputTilesGlitch()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Arrow key seek interval'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      '5',
    );
    for (final invalid in ['', '0', '-1', '1.5', '3601', 'abc']) {
      await tester.enterText(find.byType(TextField), invalid);
      await tester.pump();
      final ok = tester.widget<ShioriButton>(
        find.widgetWithText(ShioriButton, 'OK'),
      );
      expect(ok.onPressed, isNull);
    }
    await tester.enterText(find.byType(TextField), '17');
    await tester.pump();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(
      container.read(playerInputProviderGlitch).requireValue.seekSeconds,
      17,
    );
    expect(find.text('17 s'), findsOneWidget);
    await tester.tap(find.text('Arrow key seek interval'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '20');
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(
      container.read(playerInputProviderGlitch).requireValue.seekSeconds,
      17,
    );
    await tester.pumpWidget(const SizedBox.shrink());
  });

  test('shortcuts and their labels follow the current interval', () {
    final seeks = <int>[];
    final actions = mobileSeekShortcutsGlitch(seeks.add);
    PlayerInputGlitch.current = const PlayerInputGlitch(seekSeconds: 30);
    actions[PlayerShortcut.seekBackShort]!();
    actions[PlayerShortcut.seekForwardShort]!();
    expect(seeks, [-30, 30]);
    expect(
      playerShortcutLabel(
        PlayerShortcut.seekForwardShort,
        AppLocalizationsEn(),
        skipIntroSeconds: 85,
      ),
      contains('30'),
    );
  });
}

class _MemoryInputGlitch extends PlayerInputNotifierGlitch {
  @override
  Future<PlayerInputGlitch> build() async => const PlayerInputGlitch();

  @override
  Future<void> set({bool? clickControls, int? seekSeconds}) async {
    final current = state.requireValue;
    state = AsyncData(
      PlayerInputGlitch(
        clickControls: clickControls ?? current.clickControls,
        seekSeconds: seekSeconds ?? current.seekSeconds,
      ),
    );
  }
}
