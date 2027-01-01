import 'dart:async';
import 'dart:io';

StreamSubscription<List<int>> downloadToFileGlitch(
  Stream<List<int>> stream,
  File file, {
  required void Function(int received) onProgress,
  required void Function(Object error, StackTrace stack) onError,
  required void Function(Object error, StackTrace stack) onWriteFailed,
  required Future<void> Function() onDone,
}) {
  final sink = file.openWrite();
  var received = 0;
  var failed = false;
  late final StreamSubscription<List<int>> subscription;
  subscription = stream.listen(
    (chunk) async {
      subscription.pause();
      try {
        sink.add(chunk);
        await sink.flush();
      } catch (e, st) {
        failed = true;
        sink.close().ignore();
        await subscription.cancel();
        onWriteFailed(e, st);
        return;
      }
      received += chunk.length;
      onProgress(received);
      subscription.resume();
    },
    onError: (Object e, StackTrace st) {
      failed = true;
      sink.close().ignore();
      onError(e, st);
    },
    cancelOnError: true,
    onDone: () async {
      if (failed) return;
      try {
        await sink.close();
      } catch (e, st) {
        onWriteFailed(e, st);
        return;
      }
      await onDone();
    },
  );
  return subscription;
}
