import 'dart:async';

import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/repositories/chapter_repository.dart';
import 'package:mangayomi/utils/log/logger.dart';

class NovelProgressGlitch {
  NovelProgressGlitch(this.chapter, {required this.incognito, this.onRead});
  final Chapter chapter;
  final bool incognito;
  final void Function(Chapter chapter)? onRead;
  Timer? _timer;
  double? _pending;
  bool _closed = false;
  Future<void> _saving = Future.value();

  void update(double offset, double extent, {required bool immediate}) {
    if (_closed ||
        incognito ||
        !offset.isFinite ||
        !extent.isFinite ||
        extent <= 0) {
      return;
    }
    _pending = (offset / extent).clamp(0.0, 1.0);
    if (immediate) {
      unawaited(flush());
    } else {
      _timer ??= Timer(const Duration(seconds: 2), () => unawaited(flush()));
    }
  }

  Future<void> flush() {
    _timer?.cancel();
    _timer = null;
    final progress = _pending;
    if (progress == null) return _saving;
    _pending = null;
    final release = chapterRepository.retainForReading(chapter);
    return _saving = chapterRepository
        .writeTransaction(() {
          final current = chapterRepository.resolveForReading(chapter);
          if (chapterRepository.findByIdSync(current.id!) == null) return;
          final value = progress.toString();
          final wasRead = current.isRead == true;
          final read = wasRead || progress >= 0.9;
          if (current.lastPageRead == value && current.isRead == read) return;
          current
            ..lastPageRead = value
            ..isRead = read
            ..updatedAt = DateTime.now().millisecondsSinceEpoch;
          chapterRepository.putSync(current);
          chapter
            ..lastPageRead = value
            ..isRead = read;
          if (read && !wasRead) {
            final callback = onRead;
            if (callback != null) {
              scheduleMicrotask(() => callback(current));
            }
          }
        })
        .whenComplete(release)
        .catchError((Object error) {
          AppLogger.log(
            'Novel progress save: $error',
            logLevel: LogLevel.error,
          );
        });
  }

  void close() {
    _closed = true;
    unawaited(flush());
  }
}
