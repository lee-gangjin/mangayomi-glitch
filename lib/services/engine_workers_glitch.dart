import 'dart:isolate';

final _workers = <int, Isolate>{};
int _nextWorker = 0;
final _exits = RawReceivePort((Object? id) => _workers.remove(id))
  ..keepIsolateAlive = false;

Isolate engineWorkerGlitch(Isolate isolate) {
  final id = _nextWorker++;
  _workers[id] = isolate;
  isolate.addOnExitListener(_exits.sendPort, response: id);
  return isolate;
}

void stopEngineWorkersGlitch() {
  for (final worker in _workers.values) {
    worker.kill(priority: Isolate.immediate);
  }
  _workers.clear();
}
