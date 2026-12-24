import 'model_store_glitch.dart';

import 'package:mangayomi/glitch/providers/neural_engine_glitch.dart';

import 'janai_auto_glitch.dart';

import 'dart:async';
import 'dart:io';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'package:crypto/crypto.dart';
import 'package:path_provider/path_provider.dart';
import 'package:mangayomi/glitch/services/download_manager/upscaled_image_glitch.dart';

import 'package:mangayomi/glitch/services/upscale/remote_upscale_glitch.dart';
import 'package:mangayomi/glitch/services/upscale/remote_upscale_budget_glitch.dart';
import 'package:mangayomi/glitch/services/upscale/remote_upscale_server_limit_glitch.dart';
import 'package:mangayomi/glitch/services/upscale/remote_upscale_worker_glitch.dart';
import 'package:mangayomi/glitch/services/upscale/upscale_glitch.dart';
import 'package:mangayomi/glitch/services/upscale/upscale_native_glitch.dart';
import 'package:mangayomi/glitch/services/upscale/upscale_metalfx_glitch.dart';

import 'package:mangayomi/glitch/services/upscale/upscale_limit_glitch.dart';

export 'package:mangayomi/glitch/services/upscale/upscale_native_glitch.dart'
    show upscaleFileGlitch;

typedef UpscaleCacheEntryGlitch = ({
  String? path,
  String? failure,
  int? failedLimit,
  int size,
  DateTime modified,
  String hash,
});

enum UpscaleStageGlitch { waiting, processing, ready, failed }

class UpscaleJobGlitch {
  UpscaleJobGlitch({this.background = false, this.onStage});
  final void Function(UpscaleStageGlitch)? onStage;
  final bool background;
  bool cancelled = false;
  bool generated = false;
  bool _native = false;
  final _cancelled = Completer<void>();
  String? output;
  String? failure;
}

class _PendingUpscaleGlitch {
  _PendingUpscaleGlitch(this.job, this.source, this.mode);
  final UpscaleJobGlitch job;
  final String source;
  final int mode;
  final result = Completer<String?>();
}

class UpscaleEngineGlitch {
  UpscaleEngineGlitch({
    this.directory = getTemporaryDirectory,
    this.process = upscaleFileGlitch,
    this.modelDirectory = _modelDirectory,
    this.metalFXProcess = upscaleMetalFXGlitch,
    this.coreMLProcess = upscaleNeuralGlitch,
    this.cancelNative = cancelUpscaleNativeGlitch,
    this.pauseNative = pauseUpscaleNativeGlitch,
    this.remoteProcess = remoteUpscaleProcessGlitch,
    this.remoteConfig = RemoteUpscaleConfigStoreGlitch.read,
    this.remoteActive = _storedRemoteActive,
    this.remoteConcurrency = _storedRemoteConcurrency,
    this.remoteSnapshot = _storedRemoteConfig,
    RemoteUpscaleServerLimitGlitch? serverLimit,
  }) : serverLimit = serverLimit ?? RemoteUpscaleServerLimitGlitch();

  final RemoteUpscaleServerLimitGlitch serverLimit;
  int _serverConcurrency = 1;

  Future<void> prepareRemote() async {
    final config = await remoteConfig();
    _serverConcurrency = config.activeFor(-1)
        ? await serverLimit.read(config)
        : 1;
  }

  static RemoteUpscaleConfigGlitch _storedRemoteConfig() =>
      RemoteUpscaleConfigStoreGlitch.current;
  final RemoteUpscaleConfigGlitch Function() remoteSnapshot;
  static bool _storedRemoteActive() =>
      RemoteUpscaleConfigStoreGlitch.current.active;
  static int _storedRemoteConcurrency() =>
      RemoteUpscaleConfigStoreGlitch.current.concurrency;
  final Future<Directory> Function() directory;
  static Future<String?> _modelDirectory(int mode) =>
      UpscaleModelStoreGlitch.instance.acquire(mode);
  final Future<String?> Function(int) modelDirectory;
  final int Function((String, String, int, int, String)) process;
  final Future<int> Function(String, String, int, Future<void>) metalFXProcess;
  final Future<int> Function(String, String, int, int, Future<void>)
  coreMLProcess;
  final int Function() cancelNative;
  final void Function(bool) pauseNative;

  final RemoteUpscaleProcessGlitch remoteProcess;
  final Future<RemoteUpscaleConfigGlitch> Function() remoteConfig;

  final bool Function() remoteActive;

  final int Function() remoteConcurrency;

  int get _remoteLimit => remoteConcurrency().clamp(1, _serverConcurrency);
  bool _localMode(int mode) =>
      MangaUpscaleModeGlitch.fromNative(mode).localOnly ||
      (mode != -1 && !remoteActive());
  int get concurrencyLimit =>
      remoteActive() ||
          _pending.any((p) => p.mode == -1) ||
          _actives.any((p) => p.mode == -1)
      ? _remoteLimit
      : 1;
  int concurrencyFor(int mode) => _localMode(mode) ? 1 : _remoteLimit;
  static final instance = UpscaleEngineGlitch();
  final _pending = <_PendingUpscaleGlitch>[];
  int _running = 0;
  Future<void> _preparing = Future.value();
  Future<void> _enqueueing = Future.value();
  final _actives = <_PendingUpscaleGlitch>[];
  final _pauseOwners = <Object>{};
  Completer<void>? _resume;
  final _jobs = <UpscaleJobGlitch>{};
  final _ready = <(String, String), UpscaleCacheEntryGlitch>{};

  String _revision(int mode, RemoteUpscaleConfigGlitch config, int limit) {
    if (mode == 7) return 'metalfx1-$limit';
    if (!config.activeFor(mode)) {
      final base = MangaUpscaleModeGlitch.fromNative(mode).revision ?? '$mode';
      return neuralEngineAppliesGlitch(mode) ? '$base-ne1' : base;
    }
    final effective = normalizeJaNaiModeGlitch(config.modelFor(mode));
    final hash = sha256.convert(
      utf8.encode(
        jsonEncode([
          config.url.trim(),
          config.format,
          remoteUpscaleQualityForGlitch(config.format),
          limit,
          if (isJaNaiModeGlitch(effective)) janaiRevisionGlitch,
        ]),
      ),
    );
    return 'r$effective-$hash';
  }

  final _hashes = <(String, int, DateTime), String?>{};
  int _generatedSincePrune = 0;

  bool isReadySync(String source, int mode) =>
      _ready[(
            source,
            _revision(mode, remoteSnapshot(), UpscaleLimitGlitch.current),
          )]
          ?.path !=
      null;

  Future<UpscaleCacheEntryGlitch?> cachedResult(String source, int mode) async {
    final key = (
      source,
      _revision(mode, remoteSnapshot(), UpscaleLimitGlitch.current),
    );
    final entry = _ready[key];
    if (entry == null) return null;
    final stat = await File(source).stat();
    if ((entry.failedLimit != null &&
            entry.failedLimit != UpscaleLimitGlitch.current) ||
        stat.type != FileSystemEntityType.file ||
        stat.size != entry.size ||
        (entry.path != null && !await File(entry.path!).exists())) {
      _ready.remove(key);
      return null;
    }
    if (stat.modified != entry.modified) {
      if (await compute(upscaleSourceHashGlitch, source) != entry.hash) {
        _ready.remove(key);
        return null;
      }
      _ready[key] = (
        path: entry.path,
        failure: entry.failure,
        failedLimit: entry.failedLimit,
        size: stat.size,
        modified: stat.modified,
        hash: entry.hash,
      );
    }
    return entry;
  }

  void setPaused(Object owner, bool paused) {
    if (paused) {
      if (!_pauseOwners.add(owner) || _resume != null) return;
      _resume = Completer<void>();
      try {
        pauseNative(true);
      } catch (_) {}
      pauseMetalFXGlitch(true);
    } else if (_pauseOwners.remove(owner) && _pauseOwners.isEmpty) {
      try {
        pauseNative(false);
      } catch (_) {}
      pauseMetalFXGlitch(false);
      _resume?.complete();
      _resume = null;
    }
  }

  Future<void> waitUntilIdle([UpscaleJobGlitch? job]) async {
    while (_resume != null && job?.cancelled != true) {
      await Future.any([
        _resume!.future,
        if (job != null) job._cancelled.future,
      ]);
    }
  }

  String? takeOutput(UpscaleJobGlitch job) {
    final path = job.output;
    if (path == null ||
        !job.generated ||
        _jobs.any((other) => !other.background)) {
      return null;
    }
    _ready.removeWhere((_, entry) => entry.path == path);
    return path;
  }

  bool isRunning(UpscaleJobGlitch job) =>
      _actives.any((active) => identical(active.job, job));

  void cancel(UpscaleJobGlitch job) {
    if (job.cancelled) return;
    job.cancelled = true;
    job._cancelled.complete();
    _jobs.remove(job);
    _pending.removeWhere((pending) {
      if (!identical(pending.job, job)) return false;
      pending.result.complete(null);
      return true;
    });
    if (_actives.any((active) => identical(active.job, job) && job._native)) {
      try {
        cancelNative();
      } catch (_) {}
    }
  }

  Future<String?> run(UpscaleJobGlitch job, String source, int mode) {
    final result = Completer<String?>();
    _enqueueing = _enqueueing.then((_) async {
      try {
        await _enqueue(job, source, mode, result);
      } catch (error, stack) {
        result.completeError(error, stack);
      }
    });
    return result.future;
  }

  Future<void> _enqueue(
    UpscaleJobGlitch job,
    String source,
    int mode,
    Completer<String?> result,
  ) async {
    if (job.cancelled) {
      result.complete(null);
      return;
    }
    final ready = await cachedResult(source, mode);
    if (job.cancelled) {
      result.complete(null);
      return;
    }
    if (ready != null) {
      _jobs.add(job);
      job.output = ready.path;
      job.failure = ready.failure;
      result.complete(ready.path);
      return;
    }
    if (await isUpscaledImageGlitch(source)) {
      job.failure = 'already_upscaled';
      result.complete(null);
      return;
    }
    if (job.cancelled) {
      result.complete(null);
      return;
    }
    if (!MangaUpscaleModeGlitch.fromNative(mode).localOnly) {
      await Future.any([prepareRemote(), job._cancelled.future]);
    }
    if (job.cancelled) {
      result.complete(null);
      return;
    }
    _jobs.add(job);
    final pending = _PendingUpscaleGlitch(job, source, mode);
    _pending.add(pending);
    job.onStage?.call(UpscaleStageGlitch.waiting);
    if (_actives.any((a) => a.source == source && a.mode == mode)) {
      job.onStage?.call(UpscaleStageGlitch.processing);
    }
    if (!job.background &&
        (_running >= concurrencyLimit ||
            (_localMode(mode) && _actives.any((a) => _localMode(a.mode))))) {
      for (final active in _actives) {
        if (active.job.background &&
            (!_localMode(mode) ||
                _localMode(active.mode) ||
                _running >= concurrencyLimit) &&
            active.job.output == null &&
            (active.source != source || active.mode != mode) &&
            !_pending.any(
              (p) =>
                  !p.job.background &&
                  p.source == active.source &&
                  p.mode == active.mode,
            )) {
          cancel(active.job);
          break;
        }
      }
    }
    unawaited(_drain());
    unawaited(
      pending.result.future.then(
        result.complete,
        onError: result.completeError,
      ),
    );
  }

  Future<void> _drain() async {
    if (_running >= concurrencyLimit) return;
    _running++;
    try {
      while (_pending.isNotEmpty && _running <= concurrencyLimit) {
        while (true) {
          final preparing = _preparing;
          await preparing;
          if (identical(preparing, _preparing)) break;
        }
        if (_pending.isEmpty || _running > concurrencyLimit) break;
        bool free(_PendingUpscaleGlitch p) =>
            (_resume == null || !_localMode(p.mode)) &&
            !_actives.any(
              (a) =>
                  (a.source == p.source && a.mode == p.mode) ||
                  (_localMode(p.mode) && _localMode(a.mode)),
            );
        var index = _pending.indexWhere((p) => !p.job.background && free(p));
        if (index < 0) index = _pending.indexWhere(free);
        if (index < 0) {
          if (_resume == null) break;
          await waitUntilIdle();
          continue;
        }
        final pending = _pending.removeAt(index);
        _actives.add(pending);
        try {
          pending.result.complete(
            await _executeOrdered(pending.job, pending.source, pending.mode),
          );
        } catch (error, stack) {
          pending.result.completeError(error, stack);
        } finally {
          _actives.remove(pending);
        }
      }
    } finally {
      _running--;
    }
  }

  Future<String?> _executeOrdered(
    UpscaleJobGlitch job,
    String source,
    int mode,
  ) async {
    final previous = _preparing;
    final prepared = Completer<void>();
    _preparing = prepared.future;
    void submitted() {
      if (!prepared.isCompleted) prepared.complete();
    }

    await previous;
    try {
      if (job.cancelled) return null;
      return await _execute(job, source, mode, submitted);
    } finally {
      submitted();
    }
  }

  Future<String?> _execute(
    UpscaleJobGlitch job,
    String source,
    int mode,
    void Function() submitted,
  ) async {
    final previous = await cachedResult(source, mode);
    if (job.cancelled) return null;
    if (previous != null) {
      job.failure = previous.failure;
      job.output = previous.path;
      return previous.path;
    }
    final sourceStat = await File(source).stat();
    if (job.cancelled) return null;
    var useRemote = false;
    var effective = mode;
    int? failedLimit;
    String? revision;
    String? hash;
    try {
      final cache = Directory('${(await directory()).path}/upscale_glitch_v1');
      await cache.create(recursive: true);
      final hashKey = (source, sourceStat.size, sourceStat.modified);
      final key = _hashes.containsKey(hashKey)
          ? _hashes[hashKey]
          : _hashes[hashKey] = await compute(upscaleSourceHashGlitch, source);
      if (_hashes.length > 256) _hashes.remove(_hashes.keys.first);
      if (key == null) {
        job.failure = 'size_limit';
        return null;
      }
      hash = key;
      if (job.cancelled) return null;
      final remote = MangaUpscaleModeGlitch.fromNative(mode).localOnly
          ? const RemoteUpscaleConfigGlitch()
          : await remoteConfig();
      useRemote = remote.activeFor(mode);
      if (!useRemote && MangaUpscaleModeGlitch.fromNative(mode).remoteOnly) {
        job.failure = 'remote_only';
        return null;
      }
      if (useRemote) effective = remote.modelFor(mode);
      final limit = UpscaleLimitGlitch.current;
      revision = _revision(mode, remote, limit);
      final target =
          '${cache.path}/$revision-$key.${useRemote ? 'png' : 'jpg'}';
      final autoJaNai = useRemote && isJaNaiModeGlitch(effective);
      var output = autoJaNai
          ? await cachedJaNaiOutputGlitch(target) ?? File(target)
          : File(target);
      final generated = !await output.exists();
      if (generated) {
        if (!useRemote) await waitUntilIdle(job);
        if (job.cancelled) return null;
        final neural = !useRemote && coreMLAppliesGlitch(mode);
        final generation = useRemote || mode == 7 || neural
            ? 0
            : cancelNative();
        if (!useRemote) {
          submitted();
          job.onStage?.call(UpscaleStageGlitch.processing);
        }
        final status = useRemote
            ? await RemoteUpscaleBudgetGlitch.shared.run(
                bytes: RemoteUpscaleBudgetGlitch.estimate(
                  sourceStat.size,
                  limit,
                  lossless: remote.format == 'png',
                ),
                cancelled: job._cancelled.future,
                isCancelled: () => job.cancelled,
                action: () async {
                  if (job.cancelled) return 0;
                  job.onStage?.call(UpscaleStageGlitch.processing);
                  final response = RemoteUpscaleWorkerGlitch.instance.run(
                    remoteProcess,
                    (
                      source,
                      target,
                      generation,
                      effective,
                      remote.url,
                      remote.token,
                      remote.format,
                      limit,
                    ),
                    job._cancelled.future,
                  );
                  submitted();
                  return response;
                },
              )
            : mode == 7
            ? await metalFXProcess(
                source,
                output.path,
                limit,
                job._cancelled.future,
              )
            : await _localProcess(
                neural,
                source,
                output.path,
                generation,
                mode,
                limit,
                job,
              );
        if (status != 1) {
          if (!job.cancelled && status < 0) {
            if (status == -2) failedLimit = limit;
            job.failure = switch (status) {
              -5 => 'model_missing',
              -2 => 'size_limit',
              -3 => 'unsupported',
              remoteUpscaleFailedGlitch => 'remote',
              _ => 'engine',
            };
            debugPrint(
              '[GlitchUpscale] ${useRemote ? 'remote' : 'native'} status=$status mode=$mode',
            );
          }
          return null;
        }
      }
      if (autoJaNai && generated) {
        final selected = await cachedJaNaiOutputGlitch(target);
        if (selected == null) {
          job.failure = 'remote';
          return null;
        }
        output = selected;
      }
      if (!useRemote) await waitUntilIdle(job);
      final stat = await File(source).stat();
      if (!_sameSource(sourceStat, stat) &&
          (stat.type != FileSystemEntityType.file ||
              await compute(upscaleSourceHashGlitch, source) != key)) {
        if (generated && await output.exists()) await output.delete();
        job.failure = 'source';
        return null;
      }
      if (job.cancelled) return null;
      await output.setLastModified(DateTime.now());
      job.output = output.path;
      job.generated = generated;
      _remember(source, revision, stat, hash: key, path: output.path);
      if (generated && ++_generatedSincePrune >= 8) {
        _generatedSincePrune = 0;
        await _prune(cache);
      }
      return job.cancelled ? null : output.path;
    } catch (error) {
      job.failure = 'engine';
      debugPrint('[GlitchUpscale] ${error.runtimeType}: $error');
      return null;
    } finally {
      if (!job.cancelled &&
          (job.failure == 'size_limit' || job.failure == 'unsupported') &&
          !(useRemote &&
              isJaNaiModeGlitch(effective) &&
              job.failure == 'unsupported')) {
        final stat = await File(source).stat();
        if (_sameSource(sourceStat, stat)) {
          _remember(
            source,
            revision ??
                _revision(
                  mode,
                  await remoteConfig(),
                  UpscaleLimitGlitch.current,
                ),
            stat,
            hash: hash ?? '',
            failure: job.failure,
            failedLimit: failedLimit,
          );
        }
      }
    }
  }

  bool _sameSource(FileStat before, FileStat after) =>
      after.type == FileSystemEntityType.file &&
      before.size == after.size &&
      before.modified == after.modified;

  void _remember(
    String source,
    String revision,
    FileStat stat, {
    required String hash,
    String? path,
    String? failure,
    int? failedLimit,
  }) {
    _ready[(source, revision)] = (
      path: path,
      failure: failure,
      failedLimit: failedLimit,
      size: stat.size,
      modified: stat.modified,
      hash: hash,
    );
    while (_ready.length > 64) {
      _ready.remove(_ready.keys.first);
    }
  }

  Future<void> _prune(Directory directory) async {
    final protected = _jobs.map((job) => job.output).toSet();
    final files = <({File file, FileStat stat})>[];
    await for (final file in directory.list()) {
      if (file is File) files.add((file: file, stat: await file.stat()));
    }
    files.sort((a, b) => b.stat.modified.compareTo(a.stat.modified));
    var bytes = 0;
    for (var i = 0; i < files.length; i++) {
      final item = files[i];
      bytes += item.stat.size;
      if ((bytes > 128 * 1024 * 1024 || i >= 64) &&
          !protected.contains(item.file.path)) {
        try {
          await item.file.delete();
        } catch (_) {}
      }
    }
  }
}

extension on UpscaleEngineGlitch {
  Future<int> _localProcess(
    bool neural,
    String source,
    String output,
    int generation,
    int mode,
    int limit,
    UpscaleJobGlitch job,
  ) async {
    if (neural && NeuralEngineGlitch.android) {
      final status = await coreMLProcess(
        source,
        output,
        mode,
        limit,
        job._cancelled.future,
      );
      if (status != -3 || job.cancelled) return status;
    }
    final models = await modelDirectory(mode);
    if (models == null) return -5;
    try {
      if (job.cancelled) return 0;
      if (neural && !NeuralEngineGlitch.android) {
        final status = await coreMLProcess(
          source,
          output,
          mode,
          limit,
          job._cancelled.future,
        );
        if (status != -3 || Platform.isIOS) return status;
        if (job.cancelled) return 0;
      }
      job._native = true;
      return await compute(process, (
        source,
        output,
        neural ? cancelNative() : generation,
        mode,
        models,
      ));
    } finally {
      UpscaleModelStoreGlitch.instance.release(mode);
    }
  }
}

Future<String?> upscaleSourceHashGlitch(String source) async {
  final file = File(source);
  if (await file.length() > 32 * 1024 * 1024) return null;
  return (await sha256.bind(file.openRead()).first).toString();
}
