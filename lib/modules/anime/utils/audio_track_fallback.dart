import 'package:mangayomi/modules/anime/utils/audio_track_label.dart';
import 'package:media_kit/media_kit.dart';

final _audioDecoderErrorPattern = RegExp(
  r'''failed to initialize a decoder for codec\s+['"]([^'"]+)['"]''',
  caseSensitive: false,
);

final _genericAudioDecoderErrorPattern = RegExp(
  r'\berror decoding audio\b',
  caseSensitive: false,
);

String? audioDecoderCodecFromError(String message) {
  return _audioDecoderErrorPattern.firstMatch(message)?.group(1)?.trim();
}

bool isAudioDecoderInitializationError(String message) {
  return audioDecoderCodecFromError(message) != null ||
      _genericAudioDecoderErrorPattern.hasMatch(message);
}

String audioTrackFallbackKey(AudioTrack track) {
  return '${track.uri ? 'external' : 'embedded'}:${track.id}';
}

/// Orders playable alternatives while retaining the order provided by mpv.
/// Tracks in the requested language are preferred, while tracks and codecs
/// that already failed are excluded.
List<AudioTrack> audioTrackFallbackCandidates({
  required AudioTrack failedTrack,
  required Iterable<AudioTrack> availableTracks,
  String? requestedLanguage,
  Set<String> failedTrackKeys = const {},
  Set<String> failedCodecs = const {},
}) {
  final failedKey = audioTrackFallbackKey(failedTrack);
  final failedCodec = _normalizedCodec(failedTrack.codec);
  final excludedCodecs = <String>{
    ...failedCodecs.map((codec) => codec.trim().toLowerCase()),
    ?failedCodec,
  };

  // GLITCH
  final language = requestedLanguage ?? failedTrack.language;
  final prefer = language != null && language.trim().isNotEmpty;
  final preferred = <AudioTrack>[];
  final others = <AudioTrack>[];
  for (final track in availableTracks) {
    if (track.id == 'auto' || track.id == 'no') continue;
    final key = audioTrackFallbackKey(track);
    if (key == failedKey ||
        failedTrackKeys.contains(key) ||
        _isExcludedCodec(track.codec, excludedCodecs)) {
      continue;
    }
    if (prefer && audioTrackLanguagesMatch(track.language, language)) {
      preferred.add(track);
    } else {
      others.add(track);
    }
  }
  if (preferred.isEmpty) return others;
  return preferred..addAll(others);
}

String? _normalizedCodec(String? codec) {
  final normalized = codec?.trim().toLowerCase();
  return normalized == null || normalized.isEmpty ? null : normalized;
}

bool _isExcludedCodec(String? codec, Set<String> excludedCodecs) {
  final normalized = _normalizedCodec(codec);
  return normalized != null && excludedCodecs.contains(normalized);
}
