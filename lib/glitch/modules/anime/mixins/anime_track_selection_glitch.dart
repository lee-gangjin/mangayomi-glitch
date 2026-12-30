// ignore_for_file: invalid_use_of_protected_member
part of '../../../../modules/anime/mixins/anime_track_selection_mixin.dart';

extension _AnimeTrackSelectionGlitch<T extends riv.ConsumerStatefulWidget>
    on AnimeTrackSelectionMixin<T> {
  void _initializeDefaultTracksGlitch() {
    if (!mediaTracksReadyGlitch(trackPlayer.state)) return; // GLITCH
    if (!subtitleStartupGlitch.finished) {
      // GLITCH
      final sources = firstVideoForTracks.subtitles ?? [];
      unawaited(
        subtitleStartupGlitch.select(
          startupSubtitleTrackGlitch(
            active: activeSubtitleTrack,
            enabled: subtitlesOnByDefault,
            source:
                findPreferredSourceSubtitleTrack(sources) ??
                sources.firstOrNull,
            embedded: _findPreferredSubtitleTrack(
              trackPlayer.state.tracks.subtitle
                  .where((t) => t.id != 'auto' && t.id != 'no')
                  .toList(),
            ),
          ),
          (track) => setSubtitleTrack(track, initialGlitch: true),
        ),
      );
    }
    if (!initSubtitleAndAudio) return;
    initSubtitleAndAudio = false;

    if (activeAudioTrack != null) {
      try {
        unawaited(setAudioTrack(activeAudioTrack!));
      } catch (_) {}
    } else if (firstVideoForTracks.audios?.isNotEmpty ?? false) {
      try {
        final preferredSource = findPreferredSourceAudioTrack(
          firstVideoForTracks.audios!,
        );
        final at = preferredSource ?? firstVideoForTracks.audios!.first;
        final track = AudioTrack.uri(
          at.file ?? "",
          title: at.label,
          language: at.label,
        );
        activeAudioTrack = track;
        unawaited(setAudioTrack(track));
      } catch (_) {}
    } else {
      unawaited(syncActiveAudioTrackFromMpv());
    }
  }

  Future<void> _syncActiveSubtitleTrackGlitch() async {
    if (!mounted) return;
    try {
      final active = await subtitleSyncGlitch.read(
        // GLITCH
        () async =>
            subtitleTracksGlitch(trackPlayer)
                .canonical(await _activeSubtitleTrackFn()),
        ready: () =>
            mounted &&
            !initSubtitleAndAudio &&
            subtitleStartupGlitch.finished, // GLITCH
      );
      if (!mounted || active == null) return; // GLITCH
      if (active.id != 'auto') {
        if (activeSubtitleTrack?.id != active.id ||
            activeSubtitleTrack?.title != active.title ||
            activeSubtitleTrack?.language != active.language) {
          if (mounted) {
            setState(() {
              activeSubtitleTrack = active;
            });
          }
        }
      }
    } catch (_) {}
  }

  Future<void> _setSubtitleTrackGlitch(
    SubtitleTrack track, {
    bool initialGlitch = false,
  }) async {
    if (!initialGlitch) subtitleStartupGlitch.cancel(); // GLITCH
    final revisionGlitch = subtitleStartupGlitch.revision; // GLITCH
    try {
      track = subtitleTracksGlitch(trackPlayer).canonical(track);
      await subtitleTranslationPlayerGlitch(trackPlayer).stop();
      await subtitleSyncGlitch.select(
        () => setSubtitleTrackGlitch(trackPlayer, track),
      );
      if (!mounted ||
          (initialGlitch && revisionGlitch != subtitleStartupGlitch.revision)) {
        return; // GLITCH
      }
      activeSubtitleTrack = subtitleTracksGlitch(trackPlayer).canonical(track);
    } catch (error, stackTrace) {
      AppLogger.log(
        'Subtitle selection failed: $error\n$stackTrace',
        logLevel: LogLevel.error,
      );
      if (initialGlitch) rethrow; // GLITCH
      if (mounted) botToast(context.l10n.failed);
    }
  }
}
