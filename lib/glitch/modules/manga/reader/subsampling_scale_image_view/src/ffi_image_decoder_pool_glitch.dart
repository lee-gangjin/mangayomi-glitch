part of '../../../../../../modules/manga/reader/subsampling_scale_image_view/src/ffi_image_decoder.dart';

const int decoderIsolatesGlitch = 2;

const int decoderIsolateCacheSizeGlitch = 2;

final _pools = Expando<_DecoderPoolGlitch>();

class _DecoderPoolGlitch {
  final isolates = <Isolate>[];
  final ports = <SendPort>[];
  final receivePorts = <ReceivePort>[];
}

extension FfiImageDecoderPoolGlitch on FfiImageDecoder {
  Future<void> spawnExtraIsolatesGlitch() async {
    final pool = _DecoderPoolGlitch();
    for (var i = 1; i < decoderIsolatesGlitch; i++) {
      final receivePort = ReceivePort();
      final isolate = await Isolate.spawn(
        FfiImageDecoder._cIsolateEntryPoint,
        receivePort.sendPort,
      );
      final ready = Completer<SendPort>();
      receivePort.listen((message) {
        if (message is SendPort && !ready.isCompleted) ready.complete(message);
      });
      pool.ports.add(await ready.future);
      pool.isolates.add(engineWorkerGlitch(isolate));
      pool.receivePorts.add(receivePort);
    }
    _pools[this] = pool;
  }

  SendPort sendPortForGlitch(String filePath) {
    final pool = _pools[this];
    if (pool == null || pool.ports.isEmpty) return _sendPort!;
    final slot = slotForPathGlitch(filePath, pool.ports.length + 1);
    return slot == 0 ? _sendPort! : pool.ports[slot - 1];
  }

  void releaseExtraIsolatesGlitch() {
    for (final port in _pools[this]?.ports ?? const <SendPort>[]) {
      port.send('release');
    }
  }

  void stopExtraIsolatesGlitch() {
    final pool = _pools[this];
    if (pool == null) return;
    _pools[this] = null;
    for (final port in pool.ports) {
      try {
        port.send('dispose');
      } catch (_) {}
    }
    for (final isolate in pool.isolates) {
      isolate.kill(priority: Isolate.immediate);
    }
    for (final receivePort in pool.receivePorts) {
      receivePort.close();
    }
  }
}

int slotForPathGlitch(String path, int slots) =>
    slots <= 1 ? 0 : path.hashCode.abs() % slots;
