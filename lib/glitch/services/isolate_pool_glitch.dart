part of '../../services/isolate_service.dart';

class _GlitchWorkerStopped implements Exception {
  final Object reason;
  _GlitchWorkerStopped(this.reason);
  @override
  String toString() => 'Extension worker stopped: $reason';
}

void _glitchWorkerEntry(dynamic data) =>
    _glitchCachedWorkerEntry(data as _IsolateData);

Future<void> _glitchCachedWorkerEntry(_IsolateData isolateData) async {
  BackgroundIsolateBinaryMessenger.ensureInitialized(
    isolateData.rootIsolateToken,
  );
  await initializeDateFormatting();
  isar = await StorageProvider().initDB(null, inspector: kDebugMode);
  final receivePort = ReceivePort();
  Zone.current
      .fork(
        specification: ZoneSpecification(
          print: (self, parent, zone, line) {
            isolateData.sendPort.send(line);
          },
        ),
      )
      .run(() async {
        isolateData.sendPort.send(receivePort.sendPort);
        receivePort.listen((message) async {
          if (message is Map<String, dynamic>) {
            final responsePort = message['responsePort'] as SendPort;
            try {
              final result = await GlitchSniProxy.withManagedSni(
                message['managedSni'] == true,
                () => glitchHandleWorkerRequest(message),
              );
              responsePort.send({'success': true, 'data': result});
            } catch (e) {
              responsePort.send({'success': false, 'error': e.toString()});
            } finally {
              useLogger = false;
            }
          } else if (message == 'dispose') {
            receivePort.close();
          }
        });
      });
}

Future<dynamic> glitchHandleWorkerRequest(Map<String, dynamic> message) async {
  final url = message['url'] as String?;
  final page = message['page'] as int?;
  final query = message['query'] as String?;
  final filterList = message['filterList'] as List?;
  final source = message['source'] as Source;
  final serviceType = message['serviceType'] as String?;
  final useLoggerValue = message['useLogger'] as bool?;
  final port = message['cfPort'] as int?;
  if (port != null) cfPort = port;
  final key = message['webviewKey'] as String?;
  if (key != null) webviewFetchKeyGlitch = key;
  if (useLoggerValue != null) useLogger = useLoggerValue;
  ExitRouteGlitch.ambientSource = source.id;
  final exit = ExitRouteGlitch.ambient = message['exitGlitch'] as String?;
  return ExitRouteGlitch.run(exit, () async {
    final service = getCachedExtensionService(source);
    try {
      switch (serviceType) {
        case 'prepareRuntimeGlitch':
          if (service is JsExtensionService) service.prepareRuntimeGlitch();
          return null;
        case 'supportsReadProgressGlitch':
          return glitchSupportsReadProgress(service);
        case 'setReadProgressGlitch':
          return await glitchSetReadProgress(service, url!, query!);
        case 'getDetail':
          return await glitchGetDetail(
            service,
            url!,
            (message['knownGlitch'] as List?)?.cast<String>(),
          );
        case 'getPopular':
          return await service.getPopular(page!);
        case 'getLatestUpdates':
          return await service.getLatestUpdates(page!);
        case 'search':
          return await service.search(query!, page!, filterList!);
        case 'getVideoList':
          return await service.getVideoList(url!);
        case 'getPageList':
          return await service.getPageList(url!);
        case 'getHtmlContent':
          return await service.getHtmlContent(query ?? '', url!);
        case 'getBrowseMetadataGlitch':
          return glitchBrowseMetadata(service);
        case 'getFiltersGlitch':
          return service.getFilterList().filters;
        case 'getSupportsLatestGlitch':
          return service.supportsLatest;
        case 'getHeaders':
          return service.getHeaders();
        default:
          throw Exception('Unknown service type: $serviceType');
      }
    } finally {
      glitchResetService(service);
    }
  });
}

class _WorkerGlitch {
  Isolate? isolate;
  ReceivePort? events;
  StreamSubscription? subscription;
  SendPort? port;
  Completer<SendPort>? ready;
  Completer<dynamic>? response;
  bool busy = false;
  bool alive = false;
  int? sourceId;
  Future<void>? starting;

  Future<void> start(GetIsolateServiceGlitch pool) {
    if (alive) return Future<void>.value();
    return starting ??= _start(pool).whenComplete(() => starting = null);
  }

  Future<void> _start(GetIsolateServiceGlitch pool) async {
    await stop();
    Object? stopped;
    events = ReceivePort();
    ready = Completer<SendPort>();
    subscription = events!.listen((message) {
      if (message is SendPort) {
        if (!ready!.isCompleted) ready!.complete(message);
      } else if (message is String) {
        final logged = redactHeadersInText(message);
        final warning = logged.startsWith('LoggerLevel.warning:');
        Logger.add(
          warning ? LoggerLevel.warning : LoggerLevel.info,
          warning ? logged.replaceFirst('LoggerLevel.warning:', '') : logged,
        );
      } else {
        alive = false;
        final error = _GlitchWorkerStopped(message ?? 'isolate exited');
        stopped = error;
        if (!ready!.isCompleted) ready!.completeError(error);
        if (response != null && !response!.isCompleted) {
          response!.completeError(error);
        }
      }
    });
    try {
      final handshake = ready!.future.timeout(pool.handshakeTimeout);
      final started = Isolate.spawn<dynamic>(
        pool.entryPoint ?? _glitchWorkerEntry,
        _IsolateData(
          sendPort: events!.sendPort,
          rootIsolateToken: RootIsolateToken.instance!,
        ),
        onExit: events!.sendPort,
        onError: events!.sendPort,
      ).then((value) => isolate = engineWorkerGlitch(value));
      final values = await Future.wait<dynamic>([started, handshake]);
      if (stopped != null) throw stopped!;
      port = values[1] as SendPort;
      alive = true;
    } catch (_) {
      await stop();
      rethrow;
    }
  }

  Future<dynamic> run(
    Map<String, dynamic> message,
    Duration timeout,
    GlitchRequestCancellation? interrupt,
  ) async {
    final replies = ReceivePort();
    final result = response = Completer<dynamic>();
    final sub = replies.listen((value) {
      if (result.isCompleted) return;
      if (value is Map<String, dynamic>) {
        if (value['success'] == true) {
          result.complete(value['data']);
        } else {
          result.completeError(value['error'] ?? 'Extension request failed');
        }
      } else {
        result.completeError(StateError('Invalid isolate response: $value'));
      }
    });
    final detach = interrupt?.listen(() {
      if (!result.isCompleted) {
        result.completeError(_GlitchWorkerStopped('download interrupted'));
      }
    });
    try {
      port!.send({...message, 'responsePort': replies.sendPort});
      return await result.future.timeout(timeout);
    } finally {
      detach?.call();
      response = null;
      await sub.cancel();
      replies.close();
    }
  }

  Future<void> stop() async {
    alive = false;
    if (ready != null && !ready!.isCompleted) {
      ready!.completeError(_GlitchWorkerStopped('service stopped'));
    }
    if (response != null && !response!.isCompleted) {
      response!.completeError(_GlitchWorkerStopped('service stopped'));
    }
    isolate?.kill(priority: Isolate.immediate);
    isolate = null;
    port = null;
    await subscription?.cancel();
    subscription = null;
    events?.close();
    events = null;
  }
}

class _RequestGlitch {
  final Map<String, dynamic> message;
  final GlitchRequestPriority priority;
  final result = Completer<dynamic>();
  GlitchRequestCancellation? interrupt;
  void Function()? detach;
  bool started = false;
  _RequestGlitch(this.message, this.priority);
}

class GetIsolateServiceGlitch extends GetIsolateService {
  final int poolSize;
  final Duration requestTimeout;
  final Duration handshakeTimeout;
  final void Function(dynamic)? entryPoint;
  final _slots = <_WorkerGlitch>[];
  final _queue = <_RequestGlitch>[];
  Future<void>? _starting;
  Future<void>? _warming;
  Future<void>? _stopping;
  bool _running = false;
  int _generation = 0;

  GetIsolateServiceGlitch({
    this.poolSize = 4,
    this.requestTimeout = const Duration(seconds: 40),
    this.handshakeTimeout = const Duration(seconds: 5),
    this.entryPoint,
  });

  @override
  Future<void> start() async {
    if (_stopping != null) await _stopping;
    if (_running) return;
    await (_starting ??= _startPool().whenComplete(() => _starting = null));
  }

  Future<void> _startPool() async {
    final generation = _generation;
    if (_slots.isEmpty) {
      for (var i = 0; i < poolSize; i++) {
        _slots.add(_WorkerGlitch());
      }
    }
    try {
      await _slots.first.start(this);
      if (generation != _generation) {
        throw StateError('Isolate service stopped');
      }
      _running = true;
    } catch (_) {
      for (final worker in _slots.toList()) {
        await worker.stop();
      }
      _slots.clear();
      rethrow;
    }
    _warming ??= _warmRest(generation).whenComplete(() => _warming = null);
    _pump();
  }

  Future<void> _warmRest(int generation) async {
    for (final worker in _slots.skip(1).toList()) {
      if (generation != _generation || !_running) return;
      if (worker.alive || worker.busy) continue;
      try {
        await worker.start(this);
      } catch (_) {}
      if (generation == _generation) _pump();
    }
  }

  Future<void> warmUpGlitch({
    Duration delay = const Duration(seconds: 2),
  }) async {
    await Future<void>.delayed(delay);
    if (_running || _starting != null || _stopping != null) return;
    try {
      await start();
    } catch (_) {}
  }

  Future<void> prepareRuntimeGlitch(Source source) async {
    if (source.sourceCodeLanguage != SourceCodeLanguage.javascript ||
        source.isTorrent ||
        _stopping != null) {
      return;
    }
    if (_slots.any((worker) => worker.busy && worker.sourceId == source.id)) {
      return;
    }
    try {
      await _getGlitch<void>(
        source: source,
        serviceType: 'prepareRuntimeGlitch',
        priority: GlitchRequestPriority.background,
        exit: exitForSourceGlitch(source),
      );
    } catch (_) {}
  }

  @override
  Future<T> get<T>({
    String? url,
    int? page,
    String? query,
    List<dynamic>? filterList,
    Source? source,
    String? serviceType,
    bool? autoUpdateExtensions,
    bool? useLogger,
    GlitchRequestPriority? priority,
    GlitchRequestCancellation? cancellation,
    List<String>? knownGlitch,
  }) async {
    final exit = await ensureExitGlitch(source);
    return stampExitResultGlitch(
      await _getGlitch<T>(
        url: url,
        page: page,
        query: query,
        filterList: filterList,
        source: source,
        serviceType: serviceType,
        autoUpdateExtensions: autoUpdateExtensions,
        useLogger: useLogger,
        priority: priority,
        cancellation: cancellation,
        knownGlitch: knownGlitch,
        exit: exit,
      ),
      exit,
    );
  }

  Future<T> _getGlitch<T>({
    String? url,
    int? page,
    String? query,
    List<dynamic>? filterList,
    Source? source,
    String? serviceType,
    bool? autoUpdateExtensions,
    bool? useLogger,
    GlitchRequestPriority? priority,
    GlitchRequestCancellation? cancellation,
    List<String>? knownGlitch,
    String? exit,
  }) async {
    cancellation?.throwIfCancelled();
    if (!glitchRunsInWorker(source)) {
      await ensureWebviewServerForRequestGlitch();
      return super.get<T>(
        url: url,
        page: page,
        query: query,
        filterList: filterList,
        source: source,
        serviceType: serviceType,
        autoUpdateExtensions: autoUpdateExtensions,
        useLogger: useLogger,
      );
    }
    final generation = _generation;
    await start();
    cancellation?.throwIfCancelled();
    if (generation != _generation || !_running) {
      throw StateError('Isolate service stopped');
    }
    final job = _RequestGlitch({
      'url': ?url,
      'page': ?page,
      'query': ?query,
      'filterList': ?filterList,
      'serviceType': ?serviceType,
      'source': ?source,
      'useLogger': ?useLogger,
      'cfPort': cfPort,
      'exitGlitch': ?exit,
      'knownGlitch': ?knownGlitch,
    }, glitchEffectivePriority(priority, serviceType));
    if (cancellation?.interruptRunning == true) job.interrupt = cancellation;
    _queue.add(job);
    job.detach = cancellation?.listen(() {
      if (!job.started && _queue.remove(job)) {
        job.result.completeError(const GlitchRequestCancelled());
      }
    });
    _pump();
    if (!job.started && serviceType == 'prepareRuntimeGlitch') {
      _queue.remove(job);
      job.result.complete();
    }
    try {
      return (await job.result.future) as T;
    } finally {
      job.detach?.call();
    }
  }

  _WorkerGlitch? _idleWorker([int? sourceId]) {
    _WorkerGlitch? fresh;
    _WorkerGlitch? warm;
    _WorkerGlitch? cold;
    for (final worker in _slots) {
      if (worker.busy) continue;
      if (worker.alive && worker.sourceId == sourceId) return worker;
      if (!worker.alive) {
        cold ??= worker;
      } else if (worker.sourceId == null) {
        fresh ??= worker;
      } else {
        warm ??= worker;
      }
    }
    return fresh ?? warm ?? cold;
  }

  void _pump() {
    if (!_running) return;
    while (_queue.isNotEmpty) {
      var next = 0;
      for (var i = 1; i < _queue.length; i++) {
        if (_queue[i].priority.index < _queue[next].priority.index) next = i;
      }
      final source = _queue[next].message['source'];
      final worker = _idleWorker(source is Source ? source.id : null);
      if (worker == null) return;
      if (_queue[next].priority == GlitchRequestPriority.background &&
          _slots.length > 1 &&
          _slots.where((w) => !w.busy).length <= 1) {
        return;
      }
      final job = _queue.removeAt(next)..started = true;
      worker.busy = true;
      worker.sourceId = source is Source ? source.id : null;
      unawaited(_run(worker, job, _generation));
    }
  }

  Future<void> _run(
    _WorkerGlitch worker,
    _RequestGlitch job,
    int generation,
  ) async {
    try {
      await worker.start(this);
      if (job.message['serviceType'] != 'prepareRuntimeGlitch') {
        await ensureWebviewServerForRequestGlitch();
      }
      if (!_running || generation != _generation) {
        throw _GlitchWorkerStopped('service stopped');
      }
      job.message['cfPort'] = cfPort;
      job.message['webviewKey'] = webviewFetchKeyGlitch;
      final language = (job.message['source'] as Source?)?.sourceCodeLanguage;
      if (language == SourceCodeLanguage.mihon ||
          language == SourceCodeLanguage.javascript) {
        job.message['managedSni'] =
            GlitchSniProxy.managedPort == glitchSniProxyPort;
      }
      job.interrupt?.throwIfCancelled();
      final value = await worker.run(
        job.message,
        requestTimeout,
        job.interrupt,
      );
      if (!job.result.isCompleted) job.result.complete(value);
    } catch (error, stack) {
      if (error is TimeoutException || error is _GlitchWorkerStopped) {
        await worker.stop();
      }
      if (!job.result.isCompleted) job.result.completeError(error, stack);
    } finally {
      worker.busy = false;
      if (generation == _generation) _pump();
    }
  }

  @override
  Future<void> stop() =>
      _stopping ??= _stopPool().whenComplete(() => _stopping = null);

  Future<void> _stopPool() async {
    _generation++;
    _running = false;
    for (final job in _queue) {
      job.result.completeError(StateError('Isolate service stopped'));
    }
    _queue.clear();
    for (final worker in _slots.toList()) {
      await worker.stop();
    }
    try {
      await _starting;
    } catch (_) {}
    try {
      await _warming;
    } catch (_) {}
    _slots.clear();
  }
}
