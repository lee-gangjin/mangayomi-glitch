import 'dart:convert';

import 'package:mangayomi/glitch/repositories/live_sync_journal_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/codec_glitch.dart';

class RemoteChapterProgressGlitch {
  const RemoteChapterProgressGlitch({required this.read, this.position});

  final bool read;

  /// A page index for pictures, a 0~1 ratio for text: the form the chapter stores.
  final num? position;

  static RemoteChapterProgressGlitch? fromState(Map<String, dynamic> state) {
    if (state['deleted'] == true) return null;
    final fields = liveSyncMapGlitch(state['fields']);
    Object? field(String name) => liveSyncMapGlitch(fields[name])['value'];
    final progress = liveSyncMapGlitch(field('progress'));
    final at = progress['position'];
    final position = at is! num
        ? null
        : progress['kind'] == 'page'
        ? at.toInt() - 1
        : progress['kind'] == 'text'
        ? at / 1000000
        : null;
    return RemoteChapterProgressGlitch(
      read: liveSyncMapGlitch(field('read_state'))['read'] == true,
      position: position == null || position < 0 ? null : position,
    );
  }

  Object? decide(num? local, {bool localRead = false}) => read
      ? (localRead ? null : 'finish')
      : position != null && position! > (local ?? 0)
      ? position
      : null;
}

RemoteChapterProgressGlitch? pendingChapterProgressGlitch(
  LiveSyncJournalGlitch journal,
  int chapterId,
) {
  final row = journal.getSync('apply', 'chapter/$chapterId');
  if (row == null) return null;
  return RemoteChapterProgressGlitch.fromState(
    liveSyncMapGlitch(jsonDecode(row.data)),
  );
}
