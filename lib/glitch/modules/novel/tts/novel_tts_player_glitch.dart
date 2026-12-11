part of '../../../../modules/novel/tts/tts_player_bar.dart';

extension _NovelTtsPlayerGlitch on _TtsPlayerBarState {
  void _syncTtsCountGlitch() {
    _totalParagraphs = _tts.paragraphs.length;
  }
}
