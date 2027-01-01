import 'package:mangayomi/models/video.dart' as vid;
import 'package:media_kit/media_kit.dart';

class SubtitleStartupGlitch {
  int _generation = 0;
  int get revision => _generation;
  int _attempts = 0;
  bool _pending = false;
  bool finished = false;
  bool opening = false;

  void reset() {
    _generation++;
    _attempts = 0;
    _pending = false;
    finished = false;
  }

  void cancel() {
    _generation++;
    finished = true;
  }

  Future<void> select(
    SubtitleTrack? track,
    Future<void> Function(SubtitleTrack) apply,
  ) async {
    if (opening || finished || _pending || track == null) return;
    final generation = _generation;
    _pending = true;
    _attempts++;
    try {
      await apply(track);
      if (generation == _generation) finished = true;
    } catch (_) {
      if (generation == _generation && _attempts >= 3) finished = true;
    } finally {
      if (generation == _generation) _pending = false;
    }
  }
}

SubtitleTrack? startupSubtitleTrackGlitch({
  required SubtitleTrack? active,
  required bool enabled,
  required vid.Track? source,
  required SubtitleTrack? embedded,
}) {
  if (active != null) return active;
  if (!enabled) return SubtitleTrack.no();
  if (source == null) return embedded;
  final file = source.file ?? '';
  return file.startsWith('http') || file.startsWith('file')
      ? SubtitleTrack.uri(file, title: source.label, language: source.label)
      : SubtitleTrack.data(file, title: source.label, language: source.label);
}
