import 'package:mangayomi/glitch/utils/locale_glitch.dart';
import 'package:mangayomi/glitch/providers/upscale_prefetch_glitch.dart';
export 'package:mangayomi/glitch/providers/upscale_prefetch_glitch.dart';

import 'dart:async';
import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:mangayomi/glitch/services/upscale/upscale_engine_glitch.dart';

import 'upscale_glitch.dart';
import 'upscale_status_glitch.dart';
import '../../../../modules/manga/reader/u_chap_data_preload.dart';

import 'package:mangayomi/glitch/services/download_manager/upscaled_image_glitch.dart';

import 'prefetch_amount_glitch.dart';

Object? _queueOwnerGlitch;

class UpscalePrefetchAmountTileGlitch extends StatelessWidget {
  const UpscalePrefetchAmountTileGlitch({super.key});

  @override
  Widget build(BuildContext context) => PrefetchAmountTileGlitch(
    provider: upscalePrefetchAmountProviderGlitch,
    title: context.koGlitch ? '미리 업스케일할 수량' : 'Upscale ahead',
    fallback: 3,
  );
}

class UpscalePrefetchGlitch {
  UpscalePrefetchGlitch({UpscaleEngineGlitch? engine})
    : engine = engine ?? UpscaleEngineGlitch.instance;
  final UpscaleEngineGlitch engine;
  final _paths = <String, Future<void>>{};
  final _jobs = <UpscaleJobGlitch, String>{};
  int _generation = 0;
  int _statusGeneration = 0;
  int _amount = 3;
  int _start = 0;
  int _shown = 1;
  final _resolvedSlots = <int, String?>{};
  final _submittedSlots = <int>{};
  MangaUpscaleModeGlitch? _mode;
  final _slotKeys = <int, String>{};
  final _slotPaths = <int, String>{};
  final _stages = <int, UpscaleStageGlitch>{};

  void _publish() {
    if (_queueOwnerGlitch != this) return;
    final generation = _generation;
    scheduleMicrotask(() {
      if (_queueOwnerGlitch == this && generation == _generation) {
        upscaleQueueStatusGlitch.value = List.unmodifiable([
          for (final entry in _stages.entries)
            if (entry.key >= _start + _shown) entry.value,
        ]);
      }
    });
  }

  void prepareQueue(
    List<UChapDataPreload> pages,
    int start,
    MangaUpscaleModeGlitch mode, {
    int shown = 1,
  }) {
    reset(cancelActive: _mode != mode);
    _mode = mode;
    _start = start;
    _shown = shown;
    _queueOwnerGlitch = this;
    final previous = {
      for (final slot in _slotKeys.entries)
        slot.value: (stage: _stages[slot.key], path: _slotPaths[slot.key]),
    };
    _stages.clear();
    _slotPaths.clear();
    _slotKeys.clear();
    if (mode != MangaUpscaleModeGlitch.off) {
      String imageKey(int i) =>
          '${pages[i].chapter?.id}:${pages[i].index ?? i}';
      final images = <String>{};
      final count = _amount + (start >= 0 && start < pages.length ? 1 : 0);
      for (
        var i = max(0, start);
        i < pages.length && _slotKeys.length < count;
        i++
      ) {
        if (!images.add(imageKey(i))) continue;
        final key = pages[i].widgetKey(i);
        final retained = previous[key];
        _slotKeys[i] = key;
        final known = retained?.path ?? pages[i].resolvedFilePath;
        if (known != null) _slotPaths[i] = known;
        _stages[i] =
            retained?.stage ??
            (known != null && engine.isReadySync(known, mode.nativeMode)
                ? UpscaleStageGlitch.ready
                : UpscaleStageGlitch.waiting);
      }
    }
    _publish();
  }

  void _stage(String path, UpscaleStageGlitch stage) {
    for (final entry in _slotPaths.entries) {
      if (entry.value == path) _stages[entry.key] = stage;
    }
    _publish();
  }

  void listenSettings(
    WidgetRef ref,
    int? mangaId,
    Future<void> Function() refresh,
  ) {
    void changed() {
      reset();
      if (ref.context.mounted) unawaited(refresh());
    }

    ref.listenManual(
      effectiveMangaUpscaleProviderGlitch(mangaId),
      (_, _) => changed(),
    );
    ref.listenManual(upscalePrefetchAmountProviderGlitch, (_, _) => changed());
  }

  void reset({bool cancelActive = true}) {
    _generation++;
    final retained = <String>{
      if (!cancelActive)
        for (final entry in _jobs.entries)
          if (!entry.key.cancelled && engine.isRunning(entry.key)) entry.value,
    };
    _paths.removeWhere((path, _) => !retained.contains(path));
    _resolvedSlots.clear();
    _submittedSlots.clear();
    for (final job in _jobs.keys.toList()) {
      if (cancelActive || !engine.isRunning(job)) engine.cancel(job);
    }
    if (cancelActive) {
      _statusGeneration++;
      _slotKeys.clear();
      _slotPaths.clear();
      _stages.clear();
      _publish();
    }
  }

  MangaUpscaleModeGlitch beginSession(WidgetRef ref, int? mangaId) {
    final amount = ref.read(upscalePrefetchAmountProviderGlitch).asData?.value;
    if (amount == null) return MangaUpscaleModeGlitch.off;
    _amount = amount;
    return ref
            .read(effectiveMangaUpscaleProviderGlitch(mangaId))
            .asData
            ?.value ??
        MangaUpscaleModeGlitch.off;
  }

  int aheadFor(int preloadAmount, MangaUpscaleModeGlitch mode) =>
      mode == MangaUpscaleModeGlitch.off
      ? preloadAmount
      : max(
          preloadAmount,
          _slotKeys.isEmpty ? _amount : _slotKeys.keys.last - _start,
        );

  void maybeAdd({
    required int index,
    required int startIdx,
    required String? path,
    required MangaUpscaleModeGlitch mode,
    String? pageKey,
  }) {
    if (mode == MangaUpscaleModeGlitch.off) return;
    if (mode != _mode || startIdx != _start || !_slotKeys.containsKey(index)) {
      return;
    }
    if (pageKey != null && pageKey != _slotKeys[index]) return;
    if (path == null) {
      _resolvedSlots[index] = null;
      _drainResolved();
      return;
    }
    _slotPaths[index] = path;
    unawaited(_checkReady(path, mode.nativeMode, _generation));
    _resolvedSlots[index] = path;
    _drainResolved();
  }

  void failed(int index, {String? pageKey}) {
    if (!_stages.containsKey(index)) return;
    if (pageKey != null && pageKey != _slotKeys[index]) return;
    _resolvedSlots[index] = null;
    _stages[index] = UpscaleStageGlitch.failed;
    _publish();
    _drainResolved();
  }

  void _drainResolved() {
    for (final index in _slotKeys.keys) {
      if (_submittedSlots.contains(index)) continue;
      if (!_resolvedSlots.containsKey(index)) break;
      _submittedSlots.add(index);
      final path = _resolvedSlots[index];
      if (path != null) unawaited(add(path, _mode!.nativeMode));
    }
  }

  Future<void> _checkReady(String path, int mode, int generation) async {
    try {
      final cached = await engine.cachedResult(path, mode);
      final downloaded = await isUpscaledImageGlitch(path);
      if (generation != _generation) return;
      if (downloaded || cached?.path != null) {
        _stage(path, UpscaleStageGlitch.ready);
      } else if (cached?.failure != null) {
        _stage(path, UpscaleStageGlitch.failed);
      }
    } catch (_) {}
  }

  Future<void> add(String path, int mode) {
    return _paths.putIfAbsent(path, () {
      final generation = _generation;
      final statusGeneration = _statusGeneration;
      late final Future<void> work;
      work = Future<void>.microtask(() async {
        if (generation != _generation) return;
        do {
          final job = UpscaleJobGlitch(
            background: true,
            onStage: (stage) {
              if (statusGeneration == _statusGeneration) _stage(path, stage);
            },
          );
          _jobs[job] = path;
          try {
            final result = await engine.run(job, path, mode);
            if (statusGeneration != _statusGeneration) return;
            if (job.cancelled) {
              if (!identical(_paths[path], work)) return;
              _stage(path, UpscaleStageGlitch.waiting);
              continue;
            }
            _stage(
              path,
              result != null || job.failure == 'already_upscaled'
                  ? UpscaleStageGlitch.ready
                  : UpscaleStageGlitch.failed,
            );
            return;
          } catch (_) {
            if (statusGeneration == _statusGeneration) {
              _stage(path, UpscaleStageGlitch.failed);
            }
            return;
          } finally {
            engine.cancel(job);
            _jobs.remove(job);
          }
        } while (identical(_paths[path], work));
      });
      return work;
    });
  }
}
