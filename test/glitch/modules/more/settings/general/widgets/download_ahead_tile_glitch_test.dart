import 'dart:io';

import 'package:bot_toast/bot_toast.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/glitch/modules/more/settings/general/widgets/download_ahead_tile_glitch.dart';
import 'package:mangayomi/glitch/providers/download_ahead_glitch.dart';
import 'package:mangayomi/modules/more/settings/downloads/providers/downloads_state_provider.dart';
import 'package:mangayomi/router/router.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('a typed number is saved and invalid input is rejected', (
    tester,
  ) async {
    final directory = Directory.systemTemp.createTempSync('ahead-tile');
    final store = DownloadAheadGlitch.anime;
    final original = store.file;
    final file = File('${directory.path}/glitch_download_ahead_anime');
    store
      ..file = (() async => file)
      ..current = 0;
    addTearDown(() {
      store
        ..file = original
        ..current = 0;
      directory.deleteSync(recursive: true);
    });
    await tester.runAsync(store.reload);
    final container = ProviderContainer();
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          navigatorKey: navigatorKey,
          builder: BotToastInit(),
          navigatorObservers: [BotToastNavigatorObserver()],
          home: const Scaffold(body: DownloadAheadTileGlitch.anime()),
        ),
      ),
    );
    Future<void> settle(bool Function() ready) async {
      final deadline = DateTime.now().add(const Duration(seconds: 10));
      while (!ready()) {
        expect(DateTime.now().isBefore(deadline), isTrue);
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 5)),
        );
        await tester.pump();
      }
    }

    Future<void> enter(String text) async {
      await tester.tap(find.text('Download ahead while watching anime'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField), text);
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
    }

    await settle(
      () => container.read(animeDownloadAheadProviderGlitch).hasValue,
    );
    await enter('7');
    await settle(() => store.current == 7);
    await tester.pump();
    expect(find.text('7'), findsOneWidget);
    expect(file.readAsStringSync(), '7');

    for (final invalid in ['51', 'abc', '-2']) {
      await enter(invalid);
      await settle(
        () => find.text('Could not save settings.').evaluate().isNotEmpty,
      );
      BotToast.cleanAll();
      await tester.pump(const Duration(milliseconds: 300));
      expect(store.current, 7);
      expect(file.readAsStringSync(), '7');
    }
  });

  testWidgets('the manga row reads and writes the upstream setting', (
    tester,
  ) async {
    final state = _MangaAhead();
    final container = ProviderContainer(
      overrides: [
        downloadAheadWhileReadingStateProvider.overrideWith(() => state),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          navigatorKey: navigatorKey,
          builder: BotToastInit(),
          navigatorObservers: [BotToastNavigatorObserver()],
          home: const Scaffold(body: DownloadAheadTileGlitch.manga()),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('3'), findsOneWidget);
    await tester.tap(find.text('Download ahead while reading manga'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), '7');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(state.saved, [7]);
    expect(find.text('7'), findsOneWidget);
    await tester.tap(find.text('Download ahead while reading manga'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), '51');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(state.saved, [7]);
    expect(find.text('Could not save settings.'), findsOneWidget);
    BotToast.cleanAll();
    await tester.pump(const Duration(milliseconds: 300));
  });
}

class _MangaAhead extends DownloadAheadWhileReadingState {
  final saved = <int>[];

  @override
  int build() => 3;

  @override
  void set(int value) {
    saved.add(value);
    state = value;
  }
}
