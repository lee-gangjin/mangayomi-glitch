import 'package:mangayomi/glitch/modules/anime/utils/subtitle_tracks_glitch.dart'; // GLITCH
import 'package:mangayomi/models/video.dart' as vid;
import 'package:mangayomi/modules/anime/utils/audio_track_label.dart';
import 'package:mangayomi/modules/anime/utils/video_prefs.dart';
import 'package:media_kit/media_kit.dart';

/// Pure builders for the player's track-selection lists (video quality,
/// subtitle, audio). Shared by the settings-sheet widgets and the TV
/// d-pad panel, which used to each recompute the same dedup/sort/label
/// logic independently.
///
/// [player] is only read for its currently-loaded tracks, never mutated;
/// none of these touch playback state.
List<VideoPrefs> buildVideoQualityOptions({
  required Player player,
  required List<vid.Video> videos,
  required bool isLocal,
}) {
  // GLITCH
  if (isLocal) {
    return [
      for (final track in player.state.tracks.video)
        if (track.w != null && track.h != null)
          VideoPrefs(videoTrack: track, isLocal: true),
    ];
  }
  return [
    for (final video in videos)
      VideoPrefs(
        videoTrack: VideoTrack(video.url, video.quality, video.quality),
        headers: video.headers,
        isLocal: false,
      ),
  ];
}

List<VideoPrefs> buildUniqueSubtitleOptions({
  required Player player,
  required List<vid.Video> videos,
  required bool isLocal,
}) {
  // GLITCH
  final canonical = subtitleTracksGlitch(player).canonical;
  final options = <VideoPrefs>[];
  final seen = <String>{};
  void add(SubtitleTrack track, bool local) {
    final label = subtitleTrackLabel(track);
    final title = label.isNotEmpty && label != 'None'
        ? label
        : track.title ??
              track.language ??
              track.channels ??
              (track.id == 'auto' || track.id == 'no' ? '' : track.id);
    if (title.isNotEmpty && track.id.isNotEmpty && seen.add(track.id)) {
      options.add(VideoPrefs(isLocal: local, subtitle: track, title: title));
    }
  }

  for (final track in player.state.tracks.subtitle) {
    if (track.id != 'auto' && track.id != 'no') add(canonical(track), true);
  }
  final files = <String>{};
  for (final video in videos) {
    for (final sub in video.subtitles ?? const <vid.Track>[]) {
      final file = sub.file;
      if (file == null || !files.add(file)) continue;
      final label = sub.label;
      add(
        file.startsWith('http') || file.startsWith('file')
            ? SubtitleTrack.uri(file, title: label, language: label)
            : SubtitleTrack.data(file, title: label, language: label),
        isLocal,
      );
    }
  }
  return _sortedOptions(
    options,
    VideoPrefs(isLocal: false, subtitle: SubtitleTrack.no()),
  );
}

List<VideoPrefs> buildUniqueAudioOptions({
  required Player player,
  required List<vid.Video> videos,
  required bool isLocal,
}) {
  final options = <VideoPrefs>[];
  final seen = <String>{};
  void add(AudioTrack track, bool local) {
    final label = audioTrackLabel(track);
    final title = label.isNotEmpty && label != 'None'
        ? label
        : track.title ??
              track.language ??
              track.channels ??
              (track.id == 'auto' || track.id == 'no' ? '' : track.id);
    if (title.isNotEmpty && track.id.isNotEmpty && seen.add(track.id)) {
      options.add(VideoPrefs(isLocal: local, audio: track, title: title));
    }
  }

  for (final track in player.state.tracks.audio) {
    if (track.id != 'auto' && track.id != 'no') add(track, true);
  }
  if (!isLocal) {
    final files = <String>{};
    for (final video in videos) {
      for (final audio in video.audios ?? const <vid.Track>[]) {
        final file = audio.file;
        if (file == null || !files.add(file)) continue;
        add(
          AudioTrack.uri(file, title: audio.label, language: audio.label),
          false,
        );
      }
    }
  }
  return _sortedOptions(
    options,
    VideoPrefs(isLocal: false, audio: AudioTrack.no()),
  );
}

List<VideoPrefs> _sortedOptions(List<VideoPrefs> options, VideoPrefs off) {
  options.sort((a, b) => a.title!.compareTo(b.title!));
  options.insert(0, off);
  return options;
}
