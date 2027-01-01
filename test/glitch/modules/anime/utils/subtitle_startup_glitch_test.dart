import 'package:mangayomi/l10n/l10n_delegates.dart';

import 'dart:async';

import 'package:bot_toast/bot_toast.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/models/video.dart' as vid;
import 'package:mangayomi/modules/anime/mixins/anime_track_selection_mixin.dart';
import 'package:mangayomi/modules/anime/utils/video_prefs.dart';
import 'package:media_kit/media_kit.dart';
import 'package:mangayomi/modules/anime/utils/subtitle_tracks_glitch.dart';

class _Player extends Fake implements Player {
  bool fail = false;
  Completer<void>? loading;
  int selections = 0;
  final selected = <SubtitleTrack>[];
  @override
  PlayerState state = const PlayerState();
  @override
  PlatformPlayer? get platform => null;
  @override
  Future<void> setSubtitleTrack(SubtitleTrack track) async {
    selections++;
    selected.add(track);
    if (track.uri) await loading?.future;
    if (fail) throw StateError('External subtitle was not loaded');
  }
}

class _Host extends ConsumerStatefulWidget {
  const _Host(this.player, {this.external = true, this.enabled = true});
  final bool external;
  final bool enabled;
  final Player player;
  @override
  ConsumerState<_Host> createState() => _State();
}

class _State extends ConsumerState<_Host> with AnimeTrackSelectionMixin<_Host> {
  @override
  Player get trackPlayer => widget.player;
  @override
  List<vid.Video> get trackVideos => [];
  @override
  vid.Video get firstVideoForTracks => vid.Video(
    'video',
    'auto',
    'video',
    subtitles: widget.external
        ? [vid.Track(file: 'https://example.org/sub.vtt', label: '한국어')]
        : [],
  );
  @override
  bool get isLocalForTracks => false;
  @override
  String get defaultSubtitleLanguage => 'en';
  @override
  bool get subtitlesOnByDefault => widget.enabled;
  @override
  String get preferredAudioLanguagesCsv => '';
  @override
  final selectedVideoPrefs = ValueNotifier<VideoPrefs?>(null);
  @override
  Future<void> openMediaFromTrackSelection(VideoPrefs prefs) async {}
  @override
  void dispose() {
    selectedVideoPrefs.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const Scaffold();
}

void main() {
  test('audio-only live media is ready without duration or video', () {
    expect(mediaTracksReadyGlitch(const PlayerState()), isFalse);
    expect(
      mediaTracksReadyGlitch(
        const PlayerState(tracks: Tracks(audio: [AudioTrack('1', null, null)])),
      ),
      isTrue,
    );
  });
  testWidgets('initial zero position waits for media tracks and selects once', (
    tester,
  ) async {
    final player = _Player();
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          builder: BotToastInit(),
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: _Host(player),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final state = tester.state<_State>(find.byType(_Host));
    state.initializeDefaultSubtitleAndAudioTracks();
    await tester.pump();
    expect(player.selections, 0);
    expect(state.initSubtitleAndAudio, isTrue);
    player.state = const PlayerState(
      tracks: Tracks(video: [VideoTrack('1', null, null)]),
    );
    state.initializeDefaultSubtitleAndAudioTracks();
    await tester.pump();
    expect(player.selections, 1);
    expect(state.initSubtitleAndAudio, isFalse);
    expect(state.activeSubtitleTrack?.uri, isTrue);
    state.initializeDefaultSubtitleAndAudioTracks();
    await tester.pump();
    expect(player.selections, 1);
    expect(find.text('Failed!'), findsNothing);
    expect(tester.takeException(), isNull);
  });
  Future<_State> mount(
    WidgetTester tester,
    _Player player, {
    bool external = true,
    bool enabled = true,
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          builder: BotToastInit(),
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: _Host(player, external: external, enabled: enabled),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return tester.state<_State>(find.byType(_Host));
  }

  testWidgets(
    'late embedded subtitles select preferred language without opening options',
    (tester) async {
      final player = _Player()
        ..state = const PlayerState(
          tracks: Tracks(video: [VideoTrack('1', null, null)]),
        );
      final state = await mount(tester, player, external: false);
      state.initializeDefaultSubtitleAndAudioTracks();
      await state.syncActiveSubtitleTrackFromMpv();
      expect(player.selections, 0);
      expect(state.activeSubtitleTrack, isNull);
      player.state = const PlayerState(
        tracks: Tracks(
          video: [VideoTrack('1', null, null)],
          subtitle: [
            SubtitleTrack('2', null, 'ja'),
            SubtitleTrack('3', null, 'en'),
          ],
        ),
      );
      state.initializeDefaultSubtitleAndAudioTracks();
      await tester.pump();
      expect(player.selected.single.id, '3');
      state.initializeDefaultSubtitleAndAudioTracks();
      await tester.pump();
      expect(player.selections, 1);
    },
  );

  testWidgets(
    'initial server subtitle failure retries, but does not loop forever',
    (tester) async {
      final player = _Player()
        ..fail = true
        ..state = const PlayerState(
          tracks: Tracks(video: [VideoTrack('1', null, null)]),
        );
      final state = await mount(tester, player);
      state.initializeDefaultSubtitleAndAudioTracks();
      await tester.pump();
      player.fail = false;
      state.initializeDefaultSubtitleAndAudioTracks();
      await tester.pump();
      expect(player.selections, 2);
      expect(state.activeSubtitleTrack?.uri, isTrue);
      expect(find.text('Failed!'), findsNothing);
      state.initSubtitleAndAudio = true;
      player.fail = true;
      for (var i = 0; i < 10; i++) {
        state.initializeDefaultSubtitleAndAudioTracks();
        await tester.pump();
      }
      expect(player.selections, 5);
    },
  );

  testWidgets('manual off and default off are not overwritten by late tracks', (
    tester,
  ) async {
    final player = _Player()
      ..state = const PlayerState(
        tracks: Tracks(video: [VideoTrack('1', null, null)]),
      );
    final state = await mount(tester, player, external: false);
    state.initializeDefaultSubtitleAndAudioTracks();
    await state.setSubtitleTrack(SubtitleTrack.no());
    player.state = const PlayerState(
      tracks: Tracks(
        video: [VideoTrack('1', null, null)],
        subtitle: [SubtitleTrack('2', null, 'en')],
      ),
    );
    state.initializeDefaultSubtitleAndAudioTracks();
    await tester.pump();
    expect(player.selected.map((t) => t.id), ['no']);
    await tester.pumpWidget(const SizedBox());
    player.selected.clear();
    final disabled = await mount(tester, player, enabled: false);
    disabled.initializeDefaultSubtitleAndAudioTracks();
    await tester.pump();
    expect(player.selected.single.id, 'no');
  });
  testWidgets('waits for media open even when old tracks remain visible', (
    tester,
  ) async {
    final player = _Player()
      ..state = const PlayerState(
        tracks: Tracks(video: [VideoTrack('1', null, null)]),
      );
    final state = await mount(tester, player);
    state.subtitleStartupGlitch.opening = true;
    state.initializeDefaultSubtitleAndAudioTracks();
    await tester.pump();
    expect(player.selections, 0);
    state.subtitleStartupGlitch.opening = false;
    state.initializeDefaultSubtitleAndAudioTracks();
    await tester.pump();
    expect(player.selections, 1);
  });
  testWidgets('manual off wins over an in-flight automatic subtitle load', (
    tester,
  ) async {
    final player = _Player()
      ..loading = Completer<void>()
      ..state = const PlayerState(
        tracks: Tracks(video: [VideoTrack('1', null, null)]),
      );
    final state = await mount(tester, player);
    state.initializeDefaultSubtitleAndAudioTracks();
    await tester.pump();
    await state.setSubtitleTrack(SubtitleTrack.no());
    player.loading!.complete();
    await tester.pump();
    expect(state.activeSubtitleTrack?.id, 'no');
    state.initializeDefaultSubtitleAndAudioTracks();
    await tester.pump();
    expect(player.selections, 2);
  });
}
