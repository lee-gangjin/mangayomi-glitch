import 'dart:async';
import 'dart:io';

import 'package:bot_toast/bot_toast.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shiori/shiori.dart';
import 'package:mangayomi/glitch/modules/more/settings/exit_sources_screen_glitch.dart';
import 'package:mangayomi/glitch/services/upscale/remote_upscale_glitch.dart';

import '../../../services/upscale/fake_assistant_token_glitch.dart';

import 'package:mangayomi/glitch/services/wireguard/exit_store_glitch.dart';
import 'package:mangayomi/glitch/services/wireguard/exit_tunnels_glitch.dart';
import 'package:mangayomi/glitch/services/wireguard/wireguard_tunnel_glitch.dart';
import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/l10n/l10n_delegates.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/modules/browse/sources/sources_screen.dart';
import 'package:mangayomi/modules/main_view/providers/tv_mode_provider.dart';
import 'package:mangayomi/providers/reader_state_provider.dart';
import 'package:material_ui/material_ui.dart';

List<String> _hiddenGlitch = const [];

class _HiddenGlitch extends HideItemsState {
  @override
  List<String> build() => _hiddenGlitch;
}

class _TvGlitch extends AnimeOnlyTvMode {
  @override
  bool build() => false;
}

Source _sourceGlitch(
  int id,
  String name,
  ItemType type, {
  SourceCodeLanguage language = SourceCodeLanguage.dart,
}) => Source(id: id, name: name, lang: 'en')
  ..itemType = type
  ..sourceCodeLanguage = language;

void main() {
  fakeAssistantTokenGlitch();
  late Directory directory;
  late ProviderContainer container;
  late Map<ItemType, StreamController<List<Source>>> streams;

  Future<void> prepare(
    WidgetTester tester, {
    Map<String, String> choices = const {},
    List<String> hidden = const [],
  }) async {
    _hiddenGlitch = hidden;
    await tester.runAsync(() async {
      directory = await Directory.systemTemp.createTemp('glitch-exit-sources-');
      final remote = File('${directory.path}/remote.json');
      await remote.writeAsString('{"url":""}');
      RemoteUpscaleConfigStoreGlitch.fileProvider = () async => remote;
      RemoteUpscaleConfigStoreGlitch.reset();
      await RemoteUpscaleConfigStoreGlitch.read();
      final nodeFile = File('${directory.path}/nodes.json');
      final choiceFile = File('${directory.path}/choices.json');
      await nodeFile.writeAsString(
        '[{"id":"a","name":"home"},{"id":"b","name":"tokyo"}]',
      );
      await choiceFile.writeAsString(
        '{${choices.entries.map((entry) => '"${entry.key}":"${entry.value}"').join(',')}}',
      );
      exitNodesFileGlitch.file = () async => nodeFile;
      sourceExitFileGlitch.file = () async => choiceFile;
      await exitNodesFileGlitch.reload();
      await sourceExitFileGlitch.reload();
    });
    ExitTunnelsGlitch.instance = ExitTunnelsGlitch(
      tunnels: WireguardTunnelsGlitch(
        startNative: (_) async => (handle: 1, port: 6001),
        stopNative: (_) => true,
        statusNative: (_) => null,
      ),
      setRoute: (_, _) {},
      stamp: (_) => '',
    );
    streams = {
      for (final type in ItemType.values) type: StreamController.broadcast(),
    };
    container = ProviderContainer(
      overrides: [
        hideItemsStateProvider.overrideWith(_HiddenGlitch.new),
        animeOnlyTvModeProvider.overrideWith(_TvGlitch.new),
        getSourcesStreamProvider.overrideWith(
          (ref, type) => streams[type]!.stream,
        ),
      ],
    );
    addTearDown(() {
      container.dispose();
      directory.deleteSync(recursive: true);
    });
  }

  Future<void> settle(WidgetTester tester, bool Function() done) async {
    final deadline = DateTime.now().add(const Duration(seconds: 20));
    while (!done()) {
      expect(DateTime.now().isBefore(deadline), isTrue, reason: 'timed out');
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
      await tester.pump();
    }
    await tester.pumpAndSettle();
  }

  Future<void> emit(
    WidgetTester tester,
    ItemType type,
    List<Source> sources,
  ) async {
    streams[type]!.add(sources);
    await settle(
      tester,
      () =>
          container.read(getSourcesStreamProvider(type)).asData?.value ==
          sources,
    );
  }

  Future<void> show(WidgetTester tester, {String locale = 'en'}) async {
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          builder: BotToastInit(),
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: Locale(locale),
          home: ExitSourcesScreenGlitch(assistantOffered: () async => true),
        ),
      ),
    );
    await settle(
      tester,
      () =>
          container.read(sourceExitGlitchProvider).hasValue &&
          container.read(exitNodesGlitchProvider).hasValue &&
          container.read(remoteUpscaleConfigProviderGlitch).hasValue,
    );
  }

  List<ShioriValueRow<String>> rows(WidgetTester tester) => tester
      .widgetList<ShioriValueRow<String>>(find.byType(ShioriValueRow<String>))
      .toList();

  testWidgets('sources with an exit come first and unsupported ones are off', (
    tester,
  ) async {
    await prepare(tester, choices: {'3': 'node:home', '4': 'node:tokyo'});
    await show(tester);
    await emit(tester, ItemType.manga, [
      _sourceGlitch(2, 'beta', ItemType.manga),
      _sourceGlitch(1, 'Alpha', ItemType.manga),
      _sourceGlitch(
        4,
        'Able',
        ItemType.manga,
        language: SourceCodeLanguage.mihon,
      ),
      _sourceGlitch(3, 'Zeta', ItemType.manga),
    ]);
    expect(
      [for (final row in rows(tester)) row.title.split(' · ').first],
      ['Zeta', 'Able', 'Alpha', 'beta'],
    );
    expect(find.text('home'), findsOneWidget);
    expect(find.text('tokyo'), findsNothing);
    expect(find.text('Not supported'), findsOneWidget);
    expect(
      [for (final row in rows(tester)) row.onChanged == null],
      [false, true, false, false],
    );
    await tester.tap(find.text('Not supported'));
    await tester.pumpAndSettle();
    expect(find.byType(ShioriValueRow<String>), findsNWidgets(4));
    expect(find.text('tokyo'), findsNothing);
  });

  testWidgets('a choice made from a row persists and reorders the list', (
    tester,
  ) async {
    await prepare(tester);
    await show(tester);
    await emit(tester, ItemType.manga, [
      _sourceGlitch(1, 'Alpha', ItemType.manga),
      _sourceGlitch(2, 'Beta', ItemType.manga),
    ]);
    await tester.tap(find.text('Beta · English'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('tokyo'));
    await settle(tester, () => SourceExitGlitch.current[2] != null);
    expect(SourceExitGlitch.current, {2: 'node:tokyo'});
    expect(container.read(sourceExitGlitchProvider).value, {2: 'node:tokyo'});
    expect(
      [for (final row in rows(tester)) (row.title, row.value)],
      [('Beta · English', 'node:tokyo'), ('Alpha · English', '')],
    );
    expect(find.text('tokyo'), findsOneWidget);
    expect(
      await tester.runAsync(
        () => File('${directory.path}/choices.json').readAsString(),
      ),
      '{"2":"node:tokyo"}',
    );
  });
}
