import 'dart:async';
import 'dart:io';

import 'package:mangayomi/glitch/services/upscale/upscale_engine_glitch.dart';
import 'package:mangayomi/utils/downloaded_page_file.dart';
import 'package:mangayomi/utils/reg_exp_matcher.dart';
import 'package:path/path.dart' as p;

import 'download_receipt_glitch.dart';
import 'upscaled_image_glitch.dart';

class DownloadUpscalerGlitch {
  DownloadUpscalerGlitch({required this.cancelled, UpscaleEngineGlitch? engine})
    : engine = engine ?? UpscaleEngineGlitch.instance;
  final bool Function() cancelled;
  final UpscaleEngineGlitch engine;

  void _check() {
    if (cancelled()) throw StateError('Download cancelled');
  }

  Future<void> process(
    Directory directory,
    int count,
    int mode, {
    required Future<void> Function(int) onPage,
    Future<void> Function(int)? arrived,
  }) async {
    if (count <= 0) return;
    if (mode != 7) await engine.prepareRemote();
    _check();
    var stopped = false;
    Object? failure;
    StackTrace? failureStack;
    final active = <UpscaleJobGlitch>{};
    var next = 0;
    var completed = 0;
    Future<void> progress = Future.value();
    void check() {
      _check();
      if (stopped) throw StateError('Download processing stopped');
    }

    Future<void> report() {
      final done = ++completed;
      return progress = progress.then((_) {
        check();
        return onPage(done);
      });
    }

    var originalsOnly = false;
    Future<void> page(int i) async {
      check();
      await arrived?.call(i);
      check();
      var target = File(p.join(directory.path, '${padIndex(i)}.png'));
      var upscaled = false;
      for (final ext in knownPageImageExtensions) {
        final candidate = File(p.join(directory.path, '${padIndex(i)}$ext'));
        if (await isUpscaledImageGlitch(candidate.path)) {
          target = candidate;
          upscaled = true;
          break;
        }
      }
      if (!upscaled) {
        final source = await findDownloadedPageFileAsync(directory, i);
        if (source == null || await source.length() == 0) {
          throw FileSystemException('Downloaded page missing', target.path);
        }
        if (originalsOnly) {
          check();
          await report();
          return;
        }
        String? result;
        UpscaleJobGlitch? job;
        final timer = Timer.periodic(const Duration(milliseconds: 100), (_) {
          if (cancelled() && job != null) engine.cancel(job);
        });
        try {
          do {
            check();
            active.remove(job);
            job = UpscaleJobGlitch(background: true);
            active.add(job);
            try {
              result = await engine.run(job, source.path, mode);
            } catch (_) {
              result = null;
            }
            check();
          } while (job.cancelled);
          if (result == null) {
            originalsOnly = job.failure != 'size_limit';
          } else {
            final staged = File('${target.path}.upscale-part');
            try {
              final extension = engine.takeOutput(job) == null
                  ? await writeUpscaledImageGlitch(result, staged.path)
                  : await moveUpscaledImageGlitch(result, staged.path);
              target = File(p.join(directory.path, '${padIndex(i)}$extension'));
              check();
              await staged.rename(target.path);
              upscaled = true;
            } on FormatException {
              originalsOnly = true;
            } finally {
              if (await staged.exists()) await staged.delete();
            }
          }
          if (!upscaled &&
              (!await source.exists() || await source.length() == 0)) {
            throw FileSystemException('Downloaded page missing', source.path);
          }
        } finally {
          timer.cancel();
          if (job != null) {
            active.remove(job);
            engine.cancel(job);
          }
        }
      }
      if (upscaled) {
        for (final ext in knownPageImageExtensions.where(
          (ext) => ext != p.extension(target.path),
        )) {
          final old = File(p.join(directory.path, '${padIndex(i)}$ext'));
          if (await old.exists()) await old.delete();
        }
        await updateDownloadReceiptGlitch(
          p.join(directory.path, padIndex(i)),
          target,
        );
      }
      check();
      await report();
    }

    Future<void> worker() async {
      try {
        while (!stopped && next < count) {
          await page(next++);
        }
      } catch (error, stack) {
        if (!stopped) {
          failure = error;
          failureStack = stack;
          stopped = true;
          for (final job in active) {
            engine.cancel(job);
          }
        }
      }
    }

    await Future.wait(
      List.generate(
        engine.concurrencyFor(mode).clamp(1, count),
        (_) => worker(),
      ),
    );
    if (failure != null) Error.throwWithStackTrace(failure!, failureStack!);
  }
}
