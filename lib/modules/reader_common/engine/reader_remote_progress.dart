import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/glitch/services/live_sync/account_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/runtime_glitch.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/repositories/chapter_repository.dart';

/// Coming back to the app, the reader moves on to where another device got to in this chapter.
///
/// Positions are in the form the chapter stores: a page index or a 0~1 ratio.
class ReaderRemoteProgress {
  ReaderRemoteProgress({
    required this.ref,
    required this.chapter,
    required this.current,
    required this.jump,
    required this.save,
    this.finish,
    this.isMounted,
  });

  final WidgetRef ref;
  final Chapter Function() chapter;
  final num? Function() current;
  final void Function(num position) jump;
  final void Function(num position) save;

  /// Leaves a chapter another device finished; without it the reader only moves on.
  final void Function()? finish;
  final bool Function()? isMounted;
  Timer? _debounce;
  bool _checking = false;
  bool _disposed = false;

  bool get _alive => !_disposed && (isMounted?.call() ?? true);

  bool get _syncing => ref.read(liveSyncAccountProviderGlitch).session != null;

  void shown(num position) {
    if (!_syncing) return;
    _debounce?.cancel();
    _debounce = Timer(const Duration(seconds: 2), () => save(position));
  }

  Future<void> resumed() async {
    if (!_syncing || _checking) return;
    _checking = true;
    try {
      await Future<void>.delayed(const Duration(milliseconds: 300));
      if (!_alive) return;
      final target = chapter();
      final remote = await ref
          .read(liveSyncRuntimeProviderGlitch.notifier)
          .chapterProgressGlitch(target.id!);
      if (!_alive || remote == null || !identical(target, chapter())) return;
      final decided = remote.decide(
        current(),
        localRead: target.isRead == true,
      );
      final at = remote.position;
      if (decided == 'finish' && finish != null) {
        await chapterRepository.writeTransaction(() {
          target
            ..isRead = true
            ..lastPageRead = '1'
            ..updatedAt = DateTime.now().millisecondsSinceEpoch;
          chapterRepository.putSync(target);
        });
        if (_alive) finish!();
      } else if (decided != null && at != null && at > (current() ?? 0)) {
        jump(at);
        save(at);
      }
    } finally {
      _checking = false;
    }
  }

  void dispose() {
    _disposed = true;
    _debounce?.cancel();
  }
}
