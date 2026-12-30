import 'package:mangayomi/eval/model/m_manga.dart'; // GLITCH
import 'package:mangayomi/utils/extension_request.dart'; // GLITCH
export 'package:mangayomi/utils/extension_request.dart'; // GLITCH
import 'package:mangayomi/eval/interface.dart'; // GLITCH
import 'package:mangayomi/eval/javascript/service.dart'; // GLITCH
import 'package:mangayomi/glitch/services/engine_workers_glitch.dart'; // GLITCH
import 'package:mangayomi/glitch/services/http/sni_fragment_glitch.dart'; // GLITCH
import 'package:mangayomi/glitch/services/http/webview_fetch_glitch.dart'; // GLITCH
import 'package:mangayomi/glitch/services/wireguard/exit_route_glitch.dart'; // GLITCH
import 'package:mangayomi/glitch/services/wireguard/exit_store_glitch.dart'; // GLITCH
import 'package:mangayomi/glitch/services/extension_progress_glitch.dart'; // GLITCH

import 'dart:async';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:mangayomi/eval/lib.dart';
import 'package:mangayomi/repositories/db.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/providers/storage_provider.dart';
import 'package:mangayomi/services/http/m_client.dart';
import 'package:mangayomi/utils/log/log.dart';

class _IsolateData {
  final SendPort sendPort;
  final RootIsolateToken rootIsolateToken;

  _IsolateData({required this.sendPort, required this.rootIsolateToken});
}

// GLITCH
class _WorkerStopped implements Exception {
  final Object reason;
  _WorkerStopped(this.reason);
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
      return await _dispatch(
        service,
        serviceType,
        url,
        page,
        query,
        filterList,
        (message['knownGlitch'] as List?)?.cast<String>(),
      );
    } finally {
      glitchResetService(service);
    }
  });
}

Future<dynamic> _dispatch(
  ExtensionService service,
  String? serviceType,
  String? url,
  int? page,
  String? query,
  List? filterList,
  List<String>? known,
) async {
  switch (serviceType) {
    case 'prepareRuntimeGlitch':
      if (service is JsExtensionService) service.prepareRuntimeGlitch();
      return null;
    case 'supportsReadProgressGlitch':
      return glitchSupportsReadProgress(service);
    case 'setReadProgressGlitch':
      return await glitchSetReadProgress(service, url!, query!);
    case 'getDetail':
      return await glitchGetDetail(service, url!, known);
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
}

class _IsolateWorker {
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

  Future<void> start(GetIsolateService pool) {
    if (alive) return Future<void>.value();
    return starting ??= _start(pool).whenComplete(() => starting = null);
  }

  Future<void> _start(GetIsolateService pool) async {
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
        final error = _WorkerStopped(message ?? 'isolate exited');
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
        result.completeError(_WorkerStopped('download interrupted'));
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
      ready!.completeError(_WorkerStopped('service stopped'));
    }
    if (response != null && !response!.isCompleted) {
      response!.completeError(_WorkerStopped('service stopped'));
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

class _Request {
  final Map<String, dynamic> message;
  final GlitchRequestPriority priority;
  final result = Completer<dynamic>();
  GlitchRequestCancellation? interrupt;
  void Function()? detach;
  bool started = false;
  _Request(this.message, this.priority);
}

class GetIsolateService {
  final int poolSize;
  final Duration requestTimeout;
  final Duration handshakeTimeout;
  final void Function(dynamic)? entryPoint;
  final _slots = <_IsolateWorker>[];
  final _queue = <_Request>[];
  Future<void>? _starting;
  Future<void>? _warming;
  Future<void>? _stopping;
  bool _running = false;
  int _generation = 0;

  GetIsolateService({
    this.poolSize = 4,
    this.requestTimeout = const Duration(seconds: 40),
    this.handshakeTimeout = const Duration(seconds: 5),
    this.entryPoint,
  });

  Future<void> start() async {
    if (_stopping != null) await _stopping;
    if (_running) return;
    await (_starting ??= _startPool().whenComplete(() => _starting = null));
  }

  Future<void> _startPool() async {
    final generation = _generation;
    if (_slots.isEmpty) {
      for (var i = 0; i < poolSize; i++) {
        _slots.add(_IsolateWorker());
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
    final generation = _generation;
    await Future<void>.delayed(delay);
    if (generation != _generation ||
        _running ||
        _starting != null ||
        _stopping != null) {
      return;
    }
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
      await _request<void>(
        source: source,
        serviceType: 'prepareRuntimeGlitch',
        priority: GlitchRequestPriority.background,
        exit: exitForSourceGlitch(source),
      );
    } catch (_) {}
  }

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
      await _request<T>(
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

  Future<T> _request<T>({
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
      return withExtensionService(
        source!,
        (service) async => (await _dispatch(
          service,
          serviceType,
          url,
          page,
          query,
          filterList,
          knownGlitch,
        )) as T,
      );
    }
    final generation = _generation;
    await start();
    cancellation?.throwIfCancelled();
    if (generation != _generation || !_running) {
      throw StateError('Isolate service stopped');
    }
    final job = _Request({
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

  _IsolateWorker? _idleWorker([int? sourceId]) {
    _IsolateWorker? fresh;
    _IsolateWorker? warm;
    _IsolateWorker? cold;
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

  Future<void> _run(_IsolateWorker worker, _Request job, int generation) async {
    try {
      await worker.start(this);
      if (job.message['serviceType'] != 'prepareRuntimeGlitch') {
        await ensureWebviewServerForRequestGlitch();
      }
      if (!_running || generation != _generation) {
        throw _WorkerStopped('service stopped');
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
      if (error is TimeoutException || error is _WorkerStopped) {
        await worker.stop();
      }
      if (!job.result.isCompleted) job.result.completeError(error, stack);
    } finally {
      worker.busy = false;
      if (generation == _generation) _pump();
    }
  }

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

typedef GetIsolateServiceGlitch = GetIsolateService;
final getIsolateService = GetIsolateService();

// GLITCH
bool glitchRunsInWorker(Source? source) {
  switch (source?.sourceCodeLanguage) {
    case SourceCodeLanguage.javascript:
    case SourceCodeLanguage.dart:
    case SourceCodeLanguage.mihon:
    case SourceCodeLanguage.lnreader:
      return true;
    case SourceCodeLanguage.aidoku:
    case null:
      return false;
  }
}

typedef BrowseMetadataGlitch = ({
  List<dynamic> filters,
  bool supportsLatest,
  Map<String, String> headers,
});

BrowseMetadataGlitch glitchBrowseMetadata(ExtensionService service) => (
  filters: service.getFilterList().filters,
  supportsLatest: service.supportsLatest,
  headers: service.getHeaders(),
);

Future<MManga> glitchGetDetail(
  ExtensionService service,
  String url,
  List<String>? known,
) => known != null && service is JsExtensionService
    ? service.getDetailGlitch(url, known)
    : service.getDetail(url);

void glitchResetService(ExtensionService service) {
  if (service is JsExtensionService) service.resetBetweenCallsGlitch();
}
