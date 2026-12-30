import 'package:bot_toast/bot_toast.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/models/video.dart' as vid;
import 'package:mangayomi/modules/anime/mixins/anime_track_selection_mixin.dart';
import 'package:mangayomi/modules/anime/utils/video_prefs.dart';
import 'package:media_kit/media_kit.dart';
import 'package:mangayomi/glitch/modules/anime/utils/subtitle_tracks_glitch.dart';

class _Player extends Fake implements Player {
  bool fail = true;
  SubtitleTrack? selected;
  @override
  final state = const PlayerState(
    tracks: Tracks(video: [VideoTrack('1', null, null)]),
  );
  @override
  PlatformPlayer? get platform => null;
  @override
  Future<void> setSubtitleTrack(SubtitleTrack track) async {
    if (fail) throw StateError('External subtitle was not loaded');
    selected = track;
  }
}

class _Host extends ConsumerStatefulWidget {
  const _Host(this.player, {this.videos = const [], this.language = 'en'});
  final Player player;
  final List<vid.Video> videos;
  final String language;
  @override
  ConsumerState<_Host> createState() => _State();
}

class _State extends ConsumerState<_Host> with AnimeTrackSelectionMixin<_Host> {
  @override
  Player get trackPlayer => widget.player;
  @override
  List<vid.Video> get trackVideos => widget.videos;
  @override
  vid.Video get firstVideoForTracks => widget.videos.first;
  @override
  bool get isLocalForTracks => false;
  @override
  String get defaultSubtitleLanguage => widget.language;
  @override
  bool get subtitlesOnByDefault => true;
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
  for (final language in ['en', 'ko', 'auto']) {
    testWidgets(
      'startup selects the first preferred English source, not the last visible row: $language',
      (tester) async {
        final player = _Player()..fail = false;
        final tracks = [
          vid.Track(
            file: 'https://example.org/english.ass',
            label: 'English (English [MTBB])',
          ),
          vid.Track(
            file: 'https://example.org/other.ass',
            label: 'English (English [Baal/SCY])',
          ),
          vid.Track(
            file: 'https://example.org/honorific.ass',
            label: 'Language (enm) (English [Honorific] [MTBB])',
          ),
          vid.Track(
            file: 'https://example.org/portuguese.ass',
            label: 'Portuguese (Portuguese (BR) [Crunchyroll])',
          ),
          vid.Track(
            file: 'https://example.org/spanish.ass',
            label: 'Spanish (Spanish (LA) [Crunchyroll])',
          ),
        ];
        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              home: _Host(
                player,
                videos: [vid.Video('fixture', '', '', subtitles: tracks)],
                language: language,
              ),
            ),
          ),
        );
        final state = tester.state<_State>(find.byType(_Host));
        state.initSubtitleAndAudio = false;
        state.initializeDefaultSubtitleAndAudioTracks();
        await tester.pumpAndSettle();
        expect(player.selected!.id, tracks.first.file);
        expect(state.activeSubtitleTrack!.title, tracks.first.label);
        final honorific = SubtitleTrack.uri(
          tracks[2].file!,
          title: tracks[2].label,
          language: tracks[2].label,
        );
        await state.setSubtitleTrack(honorific);
        state.initializeDefaultSubtitleAndAudioTracks();
        await tester.pumpAndSettle();
        expect(player.selected, honorific);
        expect(state.activeSubtitleTrack, honorific);
      },
    );
  }
  testWidgets('failed selection keeps the current track and permits retry', (
    tester,
  ) async {
    final player = _Player();
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          builder: BotToastInit(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: _Host(player),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final state = tester.state<_State>(find.byType(_Host));
    state.activeSubtitleTrack = SubtitleTrack.no();
    final requested = SubtitleTrack.uri('https://example.org/sub.vtt');
    await state.setSubtitleTrack(requested);
    expect(state.activeSubtitleTrack, SubtitleTrack.no());
    expect(tester.takeException(), isNull);
    player.fail = false;
    await state.setSubtitleTrack(requested);
    expect(state.activeSubtitleTrack, requested);
    subtitleTracksGlitch(player).alias('42', requested);
    await state.setSubtitleTrack(const SubtitleTrack('42', 'AI', 'ko'));
    expect(player.selected, requested);
    await tester.pumpAndSettle(const Duration(seconds: 11));
  });
}
