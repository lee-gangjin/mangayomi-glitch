import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:mangayomi/glitch/services/download_manager/downloaded_video_glitch.dart';
import 'package:http/http.dart';
import 'package:mangayomi/services/http/hls_proxy.dart';
import 'package:mangayomi/glitch/services/http/request_pace_glitch.dart';
import 'package:mangayomi/services/download_manager/download_retry.dart';

import 'package:mangayomi/glitch/models/download_job_glitch.dart';

class DownloadFetchGlitch {
  DownloadFetchGlitch(
    this.client, {
    required this.onCancel,
    required this.cancelled,
    this.attempts = 3,
    this.stall = const Duration(seconds: 30),
    this.pause = retryDelay,
    this.pace,
  });

  final Client client;
  final void Function() Function(void Function()) onCancel;
  final bool Function() cancelled;
  final int attempts;
  final Duration stall;
  final Duration Function(int attempt, {Duration? retryAfter}) pause;
  final SourcePaceGlitch? pace;

  Future<Uint8List> bytes(String url, Map<String, String>? headers) =>
      _retry((abort) async {
        final response = await _send(url, headers, abort);
        _status(response);
        final body = BytesBuilder(copy: false);
        await _pipe(response.stream, (chunk) {
          body.add(chunk);
          return null;
        });
        return body.takeBytes();
      });

  Future<void> file(
    String url,
    Map<String, String>? headers,
    File target, {
    void Function(int received, int? total)? onBytes,
    bool video = false,
  }) => _retry((abort) => _file(url, headers, target, onBytes, abort, video));

  Future<void> _file(
    String url,
    Map<String, String>? headers,
    File target,
    void Function(int received, int? total)? onBytes,
    Future<void> abort,
    bool video,
  ) async {
    final part = File('${target.path}.part');
    final meta = File('${part.path}.meta-glitch');
    var offset = 0;
    String? validator;
    if (part.existsSync()) {
      validator = _resumable(meta, url);
      offset = validator == null ? 0 : part.lengthSync();
    }
    final response = await _send(url, {
      ...?headers,
      if (offset > 0) 'Range': 'bytes=$offset-',
      if (offset > 0) 'If-Range': validator!,
    }, abort);
    if (offset > 0 && response.statusCode == 416) {
      await _drain(response);
      _remove(part);
      _remove(meta);
      throw const HttpException('Range not satisfiable');
    }
    _status(response);
    if (cancelled()) throw const DownloadCancelledGlitch();
    var total = response.contentLength;
    if (response.statusCode == 206) {
      total = _rangeTotal(response, offset);
      final returned =
          response.headers[validator?.startsWith('"') == true
              ? 'etag'
              : 'last-modified'];
      if (total == null ||
          (offset > 0 && returned != null && returned != validator)) {
        await _drain(response);
        _remove(meta);
        throw const HttpException('Invalid partial response');
      }
    } else {
      offset = 0;
    }
    final fresh = response.headers['etag'] ?? response.headers['last-modified'];
    await target.parent.create(recursive: true);
    if (cancelled()) throw const DownloadCancelledGlitch();
    if (fresh != null && !fresh.startsWith('W/')) {
      meta.writeAsStringSync(jsonEncode({'url': url, 'validator': fresh}));
    } else {
      _remove(meta);
    }
    final output = await part.open(
      mode: offset > 0 ? FileMode.append : FileMode.write,
    );
    var received = offset;
    try {
      await _pipe(response.stream, (chunk) {
        received += chunk.length;
        onBytes?.call(received, total);
        return output.writeFrom(chunk);
      });
    } finally {
      await output.close();
    }
    if (received == 0 || (total != null && received != total)) {
      throw const HttpException('Incomplete response');
    }
    if (cancelled()) throw const DownloadCancelledGlitch();
    if (video && hlsMarkupGlitch(part)) {
      _remove(part);
      _remove(meta);
      throw const DownloadRetryGlitch('Invalid video response', refresh: true);
    }
    if (!video) {
      await part.rename(target.path);
    } else {
      publishVideoGlitch(part, target);
    }
    _remove(meta);
  }

  Future<T> _retry<T>(Future<T> Function(Future<void>) body) async {
    for (var attempt = 1; ; attempt++) {
      if (cancelled()) throw const DownloadCancelledGlitch();
      try {
        final abort = Completer<void>();
        final remove = onCancel(abort.complete);
        try {
          return await body(abort.future);
        } catch (_) {
          if (!abort.isCompleted) abort.complete();
          rethrow;
        } finally {
          remove();
        }
      } on DownloadFaultGlitch {
        rethrow;
      } catch (error) {
        if (cancelled()) throw const DownloadCancelledGlitch();
        final limited = error is RateLimitedException ? error : null;
        if (attempt >= (limited == null ? attempts : rateLimitedAttempts)) {
          rethrow;
        }
        await _sleep(pause(attempt, retryAfter: limited?.retryAfter));
      }
    }
  }

  Future<void> _sleep(Duration duration) {
    final done = Completer<void>();
    final timer = Timer(duration, done.complete);
    final remove = onCancel(() {
      timer.cancel();
      if (!done.isCompleted) {
        done.completeError(const DownloadCancelledGlitch());
      }
    });
    return done.future.whenComplete(remove);
  }

  Future<StreamedResponse> _send(
    String url,
    Map<String, String>? headers,
    Future<void> abort,
  ) async {
    var uri = Uri.parse(url);
    await pace?.wait(uri);
    if (HlsProxyService.instance.isHlsAddressGlitch(uri)) {
      uri = await HlsProxyService.instance.resolveHlsGlitch(uri);
      if (cancelled()) throw const DownloadCancelledGlitch();
      final request = AbortableRequest('GET', uri, abortTrigger: abort)
        ..followRedirects = false;
      headers?.forEach((key, value) {
        if (const {'range', 'if-range'}.contains(key.toLowerCase())) {
          request.headers[key] = value;
        }
      });
      try {
        return await client.send(request).timeout(stall);
      } on ClientException {
        if (!cancelled()) await HlsProxyService.instance.resumeGlitch();
        rethrow;
      }
    }
    return SourcePaceGlitch.send(pace, uri, (url, own) {
      if (cancelled()) throw const DownloadCancelledGlitch();
      final request = AbortableRequest('GET', url, abortTrigger: abort)
        ..headers.addAll({...?headers, ...?own});
      return client.send(request).timeout(stall);
    });
  }

  void _status(StreamedResponse response) {
    final status = response.statusCode;
    if (status >= 200 && status < 300) return;
    unawaited(_drain(response));
    final limited = RateLimitedException.fromResponse(
      status,
      response.headers['retry-after'],
    );
    if (limited != null) throw limited;
    if (status == 408 || status == 425 || status >= 500) {
      throw HttpException('HTTP $status');
    }
    throw DownloadRetryGlitch('HTTP $status', refresh: true);
  }

  Future<void> _drain(StreamedResponse response) async {
    try {
      await response.stream.listen(null).cancel();
    } catch (_) {}
  }

  Future<void> _pipe(
    Stream<List<int>> stream,
    Future<void>? Function(List<int>) add,
  ) {
    final done = Completer<void>();
    late final StreamSubscription<List<int>> subscription;
    Timer? timer;
    Future<void>? writing;
    void fail(Object error, [StackTrace? stack]) {
      unawaited(subscription.cancel());
      if (!done.isCompleted) done.completeError(error, stack);
    }

    void arm() {
      timer?.cancel();
      timer = Timer(stall, () => fail(TimeoutException('Download stalled')));
    }

    subscription = stream.listen(
      (chunk) {
        arm();
        try {
          final pending = add(chunk);
          if (pending != null) {
            writing = pending.catchError(fail);
            subscription.pause(writing);
          }
        } catch (error, stack) {
          fail(error, stack);
        }
      },
      onError: fail,
      onDone: () {
        if (!done.isCompleted) done.complete();
      },
      cancelOnError: true,
    );
    final remove = onCancel(() => fail(const DownloadCancelledGlitch()));
    arm();
    return done.future.whenComplete(() {
      timer?.cancel();
      remove();
      return writing ?? Future<void>.value();
    });
  }

  static String? _resumable(File meta, String url) {
    try {
      final map = jsonDecode(meta.readAsStringSync()) as Map;
      final saved = Uri.parse(map['url'] as String);
      final next = Uri.parse(url);
      if (saved.host != next.host || saved.path != next.path) return null;
      return map['validator'] as String?;
    } catch (_) {
      return null;
    }
  }

  static int? _rangeTotal(StreamedResponse response, int offset) {
    final match = RegExp(
      r'^bytes (\d+)-(\d+)/(\d+)$',
      caseSensitive: false,
    ).firstMatch(response.headers['content-range'] ?? '');
    if (match == null || int.tryParse(match[1]!) != offset) return null;
    final total = int.tryParse(match[3]!);
    if (total == null ||
        total <= offset ||
        int.tryParse(match[2]!) != total - 1 ||
        (response.contentLength != null &&
            response.contentLength != total - offset)) {
      return null;
    }
    return total;
  }

  static void _remove(File file) {
    try {
      if (file.existsSync()) file.deleteSync();
    } catch (_) {}
  }
}

bool hlsMarkupGlitch(File file) {
  final reader = file.openSync();
  final Uint8List head;
  try {
    head = reader.readSync(64);
  } finally {
    reader.closeSync();
  }
  final text = utf8
      .decode(head, allowMalformed: true)
      .replaceFirst('\u{feff}', '')
      .trimLeft()
      .toLowerCase();
  return text.startsWith('<!doctype') ||
      text.startsWith('<html') ||
      text.startsWith('<head') ||
      text.startsWith('<body');
}
