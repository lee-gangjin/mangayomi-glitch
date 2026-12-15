import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:mangayomi/models/download.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/services/download_manager/download_gate.dart';
import 'package:mangayomi/services/download_manager/download_queue_order.dart';

import 'package:mangayomi/glitch/models/download_job_glitch.dart';

import 'package:mangayomi/glitch/repositories/download_store_glitch.dart';

typedef DownloadLimitsGlitch = ({
  int concurrent,
  int delaySeconds,
  bool wifiOnly,
});
typedef DownloadNetworkGlitch = ({bool online, bool unmetered});
typedef DownloadActivityGlitch = ({DownloadStageGlitch stage, double fraction});
typedef DownloadQueueGlitch = ({Set<int> pending, int blocked, int idle});

class DownloadRunGlitch {
  DownloadRunGlitch._(this._engine, this.job, this.wifiOnly, this.prepareOnly);
  final DownloadEngineGlitch _engine;
  final DownloadJobGlitch job;
  final bool wifiOnly;
  final bool prepareOnly;
  final _aborts = <void Function()>[];
  DownloadStageGlitch _stage = DownloadStageGlitch.queued;
  double _fraction = 0;
  double? _first;
  int _percent = -1;
  DateTime _written = DateTime.fromMillisecondsSinceEpoch(0);
  bool _aborted = false;
  Future<void> _writes = Future.value();

  Download? get row => _engine.store.row(job.id);

  bool get advanced => _first != null && _fraction > _first!;

  bool get cancelled =>
      _aborted || _engine.store.currentRow(job.id, job.generation) == null;

  void check() {
    if (cancelled) throw const DownloadCancelledGlitch();
  }

  void Function() onCancel(void Function() abort) {
    if (_aborted) {
      abort();
      return () {};
    }
    _aborts.add(abort);
    return () => _aborts.remove(abort);
  }

  Future<void> stage(DownloadStageGlitch stage) async {
    check();
    if (!await _engine.store.stage(job.id, job.generation, stage)) {
      throw const DownloadCancelledGlitch();
    }
    _stage = stage;
    _engine._publish();
  }

  Future<void> plan(String? plan) async {
    if (!await _engine.store.plan(job.id, job.generation, plan)) {
      throw const DownloadCancelledGlitch();
    }
  }

  void progress(double fraction) {
    if (_aborted) return;
    _fraction = fraction.clamp(0, 1).toDouble();
    _first ??= _fraction;
    _engine._publish();
    final percent = (_fraction * 100).floor();
    final now = _engine.now();
    if (percent == _percent ||
        now.difference(_written) < const Duration(seconds: 1)) {
      return;
    }
    _percent = percent;
    _written = now;
    _writes = _writes.then(
      (_) => _engine.store.progress(job.id, job.generation, percent),
    );
  }

  void _abort() {
    if (_aborted) return;
    _aborted = true;
    for (final abort in _aborts.toList()) {
      try {
        abort();
      } catch (_) {}
    }
    _aborts.clear();
  }
}

class DownloadEngineGlitch {
  DownloadEngineGlitch({
    required this.runner,
    required this.limits,
    required this.network,
    this.foreground = _always,
    this.canStart = _whenever,
    this.prepareAhead = _none,
    this.transferParallel = _never,
    this.prepareFirst = _never,
    this.store = const DownloadStoreGlitch(),
    this.onPending,
    this.onFailed,
    this.onCompleted,
    this.onFault,
    DateTime Function()? now,
    Duration Function(int)? delay,
  }) : now = now ?? DateTime.now,
       _delay = delay ?? downloadStartDelay;

  final Future<void> Function(DownloadRunGlitch) runner;
  final DownloadLimitsGlitch Function() limits;
  final DownloadNetworkGlitch Function() network;
  final bool Function() foreground;
  final bool Function(bool planned) canStart;
  final int Function() prepareAhead;
  final bool Function() transferParallel;
  final bool Function() prepareFirst;
  final DownloadStoreGlitch store;
  final void Function(Set<int>)? onPending;
  final void Function(int id, String detail)? onFailed;
  void Function(int id)? onCompleted;
  final void Function(int id, Object error, StackTrace stack)? onFault;
  final DateTime Function() now;
  final Duration Function(int) _delay;

  final activity = ValueNotifier<Map<int, DownloadActivityGlitch>>(const {});
  final queue = ValueNotifier<DownloadQueueGlitch>((
    pending: const {},
    blocked: 0,
    idle: 0,
  ));
  final _active = <int, DownloadRunGlitch>{};
  final _nextStart = <String, DateTime>{};
  final _wifiOnly = <int, bool>{};
  final _settlers = <int, List<Completer<void>>>{};
  Timer? _timer;
  bool _paused = false, _held = false;
  bool _pumping = false, _again = false, _closed = false;
  Completer<void>? _idle;

  static bool _always() => true;
  static bool _whenever(bool planned) => true;
  static bool _never() => false;
  static int _none() => 0;
  static const _prepareLimit = 2;

  bool get paused => _paused;
  bool get held => _held;
  int get activeCount => _active.length;

  Future<void> start({bool paused = false}) async {
    _paused = paused;
    await store.recover();
    wake();
  }

  void request(int id, {bool? wifiOnly}) {
    if (wifiOnly != null) _wifiOnly[id] = wifiOnly;
    wake();
  }

  Future<void> settled(int id) {
    if (_closed) return Future.value();
    final completer = Completer<void>();
    _settlers.putIfAbsent(id, () => []).add(completer);
    wake();
    return completer.future;
  }

  void _settle(int id) {
    for (final completer in _settlers.remove(id) ?? const <Completer<void>>[]) {
      completer.complete();
    }
  }

  void wake() {
    if (_closed) return;
    _again = true;
    if (!_pumping) unawaited(_pump());
  }

  Future<void> returned(int id, int generation) async {
    if (!_closed && await store.returned(id, generation)) wake();
  }

  void cancel(int id) {
    _wifiOnly.remove(id);
    _active[id]?._abort();
    if (!_active.containsKey(id)) _settle(id);
    wake();
  }

  void pause() {
    if (_paused) return;
    _paused = true;
    for (final run in _active.values.toList()) {
      run._abort();
    }
  }

  void resume() {
    _paused = false;
    wake();
  }

  void hold() {
    if (_held) return;
    _held = true;
    for (final run in _active.values.toList()) {
      run._abort();
    }
  }

  void release() {
    if (!_held) return;
    _held = false;
    wake();
  }

  Future<void> close() async {
    _closed = true;
    _timer?.cancel();
    for (final run in _active.values.toList()) {
      run._abort();
    }
    for (final id in _settlers.keys.toList()) {
      _settle(id);
    }
    await idle();
  }

  Future<void> idle() {
    if (!_pumping && _active.isEmpty && !_again) return Future.value();
    return (_idle ??= Completer<void>()).future;
  }

  void _rest() {
    if (_pumping || _active.isNotEmpty || _again) return;
    _idle?.complete();
    _idle = null;
  }

  void _publish() {
    activity.value = {
      for (final run in _active.values)
        run.job.id: (stage: run._stage, fraction: run._fraction),
    };
  }

  Future<void> _pump() async {
    _pumping = true;
    try {
      do {
        _again = false;
        await _schedule();
      } while (_again && !_closed);
    } catch (error, stack) {
      FlutterError.reportError(
        FlutterErrorDetails(exception: error, stack: stack),
      );
    } finally {
      _pumping = false;
      _rest();
    }
  }

  Future<void> _schedule() async {
    _timer?.cancel();
    _timer = null;
    final asked = _settlers.keys.toSet();
    final jobs = [
      for (final row in DownloadQueueOrder.sorted(await store.pending()))
        if (row.chapter.value case final chapter?
            when chapter.manga.value != null)
          DownloadJobGlitch(
            id: row.id!,
            generation: row.generation,
            stage: DownloadStageGlitch.of(row),
            source: chapterSourceKey(chapter),
            wait: DownloadWaitGlitch.of(row.detail),
            retryAt: row.retryAt,
            attempts: row.attempts,
            prepared: row.transferPlan != null,
            direct: chapter.manga.value!.itemType == ItemType.novel,
          ),
    ];
    final ids = {for (final job in jobs) job.id};
    var blockedCount = 0, idleCount = 0;
    onPending?.call(ids);
    _wifiOnly.removeWhere((id, _) => !ids.contains(id));
    for (final id in asked) {
      if (!_active.containsKey(id) &&
          (!ids.contains(id) || _paused || _held || _closed)) {
        _settle(id);
      }
    }
    if (_paused || _held || _closed) {
      queue.value = (pending: ids, blocked: 0, idle: ids.length);
      return;
    }
    final limit = limits();
    final net = network();
    for (final run in _active.values.toList()) {
      if (run.wifiOnly && !net.unmetered) run._abort();
    }
    final time = now();
    DateTime? next;
    void later(DateTime at) {
      if (next == null || at.isBefore(next!)) next = at;
    }

    final ahead = prepareAhead();
    final split = ahead > 0;
    final parallel = transferParallel();
    final sourceLimit = split && limit.delaySeconds <= 0 ? _prepareLimit : 1;
    final preparingSources = <String, int>{};
    final busy = <String>{};
    var preparing = 0, transferring = 0;
    for (final run in _active.values) {
      if (run.prepareOnly) {
        preparing++;
        preparingSources[run.job.source] =
            (preparingSources[run.job.source] ?? 0) + 1;
      } else {
        transferring++;
        busy.add(run.job.source);
      }
    }
    var ready = jobs
        .where(
          (job) =>
              job.prepared &&
              job.stage != DownloadStageGlitch.handed &&
              !_active.containsKey(job.id),
        )
        .length;
    final capacity = limit.concurrent.clamp(1, 16);
    final order = prepareFirst()
        ? [...jobs.where((j) => !j.prepared), ...jobs.where((j) => j.prepared)]
        : jobs;
    for (final job in order) {
      if (_active.containsKey(job.id)) continue;
      final current = job.stage == DownloadStageGlitch.handed
          ? null
          : store.currentRow(job.id, job.generation);
      if (current == null ||
          DownloadStageGlitch.of(current) == DownloadStageGlitch.handed) {
        idleCount++;
        continue;
      }
      final wifiOnly = _wifiOnly[job.id] ?? limit.wifiOnly;
      final blocked = !net.online
          ? DownloadWaitGlitch.network
          : wifiOnly && !net.unmetered
          ? DownloadWaitGlitch.wifi
          : job.stage == DownloadStageGlitch.waiting &&
                job.wait == DownloadWaitGlitch.app &&
                !foreground()
          ? DownloadWaitGlitch.app
          : !canStart(job.prepared)
          ? DownloadWaitGlitch.app
          : null;
      if (blocked != null) {
        blockedCount++;
        idleCount++;
        if (job.stage != DownloadStageGlitch.waiting || job.wait != blocked) {
          await store.wait(job.id, job.generation, blocked);
        }
        _settle(job.id);
        continue;
      }
      if (job.stage == DownloadStageGlitch.waiting &&
          job.wait == DownloadWaitGlitch.retry &&
          job.retryAt > time.millisecondsSinceEpoch) {
        later(DateTime.fromMillisecondsSinceEpoch(job.retryAt));
        idleCount++;
        _settle(job.id);
        continue;
      }
      final planned = current.transferPlan != null;
      final prepare = split && !planned && !job.direct;
      if (prepare) {
        if (preparing >= _prepareLimit * 2 || ready + preparing >= ahead) {
          continue;
        }
        if ((preparingSources[job.source] ?? 0) >= sourceLimit) continue;
      } else {
        if (transferring >= capacity) continue;
        if ((!parallel || job.direct) && busy.contains(job.source)) continue;
      }
      if (prepare || !split || job.direct) {
        final gate = _nextStart[job.source];
        if (gate != null && gate.isAfter(time)) {
          later(gate);
          continue;
        }
        _nextStart[job.source] = time.add(_delay(limit.delaySeconds));
      }
      if (prepare) {
        preparing++;
        preparingSources[job.source] = (preparingSources[job.source] ?? 0) + 1;
      } else {
        transferring++;
        busy.add(job.source);
        if (planned && job.prepared) ready--;
      }
      final run = DownloadRunGlitch._(this, job, wifiOnly, prepare);
      _active[job.id] = run;
      unawaited(_execute(run));
    }
    queue.value = (pending: ids, blocked: blockedCount, idle: idleCount);
    _publish();
    if (next != null) {
      final wait = next!.difference(now());
      _timer = Timer(wait.isNegative ? Duration.zero : wait, wake);
    }
  }

  Future<void> _execute(DownloadRunGlitch run) async {
    final job = run.job;
    try {
      await runner(run);
      await run._writes;
      run.check();
      if (!await store.complete(job.id, job.generation)) return;
      onCompleted?.call(job.id);
    } on DownloadCancelledGlitch {
      await _requeue(run);
    } on DownloadPreparedGlitch {
      await _requeue(run);
    } on DownloadHandedGlitch {
      await run._writes;
      await store.stage(job.id, job.generation, DownloadStageGlitch.handed);
    } on DownloadBlockedGlitch catch (error) {
      await run._writes;
      await store.wait(job.id, job.generation, error.wait);
    } on DownloadFatalGlitch catch (error, stack) {
      onFault?.call(job.id, error, stack);
      await run._writes;
      await _fail(job, error.message);
    } catch (error, stack) {
      await run._writes.catchError((Object _) => false);
      if (!run.cancelled) onFault?.call(job.id, error, stack);
      if (run.cancelled) {
        await _requeue(run);
      } else {
        await _retry(run, error);
      }
    } finally {
      if (identical(_active[job.id], run)) _active.remove(job.id);
      _settle(job.id);
      _publish();
      wake();
    }
  }

  Future<void> _requeue(DownloadRunGlitch run) async {
    await run._writes.catchError((Object _) => false);
    await store.stage(
      run.job.id,
      run.job.generation,
      DownloadStageGlitch.queued,
    );
  }

  static String _brief(Object error) {
    final text = '$error'.replaceAll(RegExp(r'\s+'), ' ').trim();
    return text.length > 160 ? text.substring(0, 160) : text;
  }

  Future<void> _fail(DownloadJobGlitch job, String detail) async {
    if (await store.fail(job.id, job.generation, detail)) {
      onFailed?.call(job.id, detail);
    }
  }

  Future<void> _retry(DownloadRunGlitch run, Object error) async {
    final job = run.job;
    if (!network().online) {
      await store.wait(job.id, job.generation, DownloadWaitGlitch.network);
      return;
    }
    final attempts = run.advanced ? 1 : job.attempts + 1;
    if (attempts >= downloadMaxAttemptsGlitch) {
      await _fail(job, '$error');
      return;
    }
    await store.wait(
      job.id,
      job.generation,
      DownloadWaitGlitch.retry,
      retryAt: now()
          .add(downloadBackoffGlitch(attempts))
          .millisecondsSinceEpoch,
      attempts: attempts,
      refresh: error is DownloadRetryGlitch && error.refresh,
      message: _brief(error),
    );
  }
}
