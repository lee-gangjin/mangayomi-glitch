import 'dart:async';

import 'package:mangayomi/repositories/db.dart';
import 'package:mangayomi/models/download.dart';

Download? downloadByChapterIdGlitch(int? chapterId) =>
    chapterId == null ? null : isar.downloads.getSync(chapterId);

final _shared = <int, _SharedDownloadWatch>{};

Stream<List<Download>> watchDownloadByChapterIdGlitch(int? chapterId) {
  if (chapterId == null) return const Stream.empty();
  return (_shared[chapterId] ??= _SharedDownloadWatch(chapterId)).stream;
}

class _SharedDownloadWatch {
  _SharedDownloadWatch(this.id) {
    _controller = StreamController<List<Download>>.broadcast(
      onListen: _open,
      onCancel: _close,
    );
  }

  final int id;
  late final StreamController<List<Download>> _controller;
  StreamSubscription<Download?>? _subscription;

  late final Stream<List<Download>> stream = _controller.stream;

  void _open() {
    _subscription ??= isar.downloads
        .watchObject(id, fireImmediately: true)
        .listen(
          (download) => _controller.add(
            download == null ? const <Download>[] : <Download>[download],
          ),
          onError: _controller.addError,
        );
  }

  void _close() {
    unawaited(_subscription?.cancel());
    _subscription = null;
    if (identical(_shared[id], this)) _shared.remove(id);
    unawaited(_controller.close());
  }
}
