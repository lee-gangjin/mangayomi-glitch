import 'package:media_kit/media_kit.dart';

bool mediaTracksReadyGlitch(PlayerState state) =>
    state.tracks.video.any((track) => track.id != 'auto' && track.id != 'no') ||
    state.tracks.audio.any((track) => track.id != 'auto' && track.id != 'no');

final _subtitleTracks = Expando<SubtitleTracksGlitch>();
SubtitleTracksGlitch subtitleTracksGlitch(Player player) =>
    _subtitleTracks[player] ??= SubtitleTracksGlitch();

class SubtitleTracksGlitch {
  final _sources = <String, SubtitleTrack>{};
  Future<void> _queue = Future.value();
  int _generation = 0;

  void reset() {
    _generation++;
    _sources.clear();
  }

  SubtitleTrack canonical(SubtitleTrack track) =>
      track.uri || track.data ? track : _sources[track.id] ?? track;

  void alias(String id, SubtitleTrack source) =>
      _sources[id] = canonical(source);

  void removeAlias(String id) => _sources.remove(id);

  bool selected(SubtitleTrack? candidate, SubtitleTrack? effective) =>
      candidate != null &&
      effective != null &&
      candidate.id != 'no' &&
      candidate.id != 'auto' &&
      canonical(candidate) == canonical(effective);

  Future<void> select(
    SubtitleTrack requested, {
    required Future<void> Function(SubtitleTrack) apply,
    required Future<String> Function(SubtitleTrack) load,
  }) {
    final generation = _generation;
    final source = canonical(requested);
    final operation = _queue.then((_) async {
      if (generation != _generation) return;
      if (!source.uri && !source.data) return apply(source);
      String? id;
      for (final entry in _sources.entries) {
        if (entry.value == source) {
          id = entry.key;
          break;
        }
      }
      id ??= await load(source);
      if (generation != _generation) return;
      if ((int.tryParse(id) ?? 0) <= 0) {
        throw StateError('External subtitle was not loaded');
      }
      _sources[id] = source;
      await apply(SubtitleTrack(id, source.title, source.language));
    });
    _queue = operation.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return operation;
  }
}

Future<void> setSubtitleTrackGlitch(Player player, SubtitleTrack track) {
  final native = player.platform;
  if (native is! NativePlayer) return player.setSubtitleTrack(track);
  return subtitleTracksGlitch(player).select(
    track,
    apply: (resolved) async {
      if ((await native.getProperty('sid')).trim() != resolved.id ||
          player.state.track.subtitle != resolved) {
        await player.setSubtitleTrack(resolved);
      }
    },
    load: (source) async {
      if (source.uri) {
        await native.command([
          'sub-add',
          source.id,
          'cached',
          source.title ?? 'external',
          source.language ?? 'auto',
        ]);
      } else {
        await player.setSubtitleTrack(source);
      }
      return (await native.getProperty('sid')).trim();
    },
  );
}
