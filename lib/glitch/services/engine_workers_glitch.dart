import 'dart:isolate';

final _workers = <Isolate>[];

Isolate engineWorkerGlitch(Isolate isolate) {
  _workers.add(isolate);
  return isolate;
}

void stopEngineWorkersGlitch() {
  for (final worker in _workers) {
    worker.kill(priority: Isolate.immediate);
  }
  _workers.clear();
}
