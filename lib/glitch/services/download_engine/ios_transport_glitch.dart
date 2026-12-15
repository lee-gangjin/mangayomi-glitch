import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:mangayomi/glitch/models/download_job_glitch.dart';
import 'package:mangayomi/glitch/services/download_manager/download_receipt_glitch.dart';
import 'package:mangayomi/glitch/services/http/hls_key_glitch.dart';
import 'package:mangayomi/glitch/services/wireguard/exit_route_glitch.dart';
import 'package:mangayomi/models/page.dart';
import 'package:path/path.dart' as p;

import 'engine_glitch.dart';
import 'fetch_glitch.dart';
import 'hls_glitch.dart';
import 'ios_channel_glitch.dart';
import 'transport_glitch.dart';

class IosDownloadTransportGlitch
    with WidgetsBindingObserver
    implements DownloadTransportGlitch {
  IosDownloadTransportGlitch({
    this.channel = iosDownloadChannelGlitch,
    bool? supported,
  }) : supported = supported ?? Platform.isIOS;

  final MethodChannel channel;
  final bool supported;
  DownloadEngineGlitch? _engine;
  bool _runtime = false, _foreground = true, _reconciling = false;
  bool _again = false;
  String? _reported;

  bool get canStart => !supported || _foreground || _runtime;

  @override
  bool get detached => true;

  void attach(DownloadEngineGlitch engine, {bool? foreground}) {
    if (!supported || identical(_engine, engine)) return;
    if (_engine case final previous?) detach(previous);
    WidgetsBinding.instance.addObserver(this);
    _engine = engine;
    _foreground = foreground ?? _foreground;
    channel.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'changed':
          unawaited(reconcile());
        case 'runtimeChanged':
          _runtime = call.arguments == true;
          _reported = null;
          engine.wake();
          unawaited(_report());
      }
    });
    engine.queue.addListener(_queueChanged);
    unawaited(reconcile());
  }

  void _queueChanged() => unawaited(_report());

  void detach(DownloadEngineGlitch owner) {
    if (!identical(owner, _engine)) return;
    owner.queue.removeListener(_queueChanged);
    channel.setMethodCallHandler(null);
    WidgetsBinding.instance.removeObserver(this);
    _engine = null;
    _reported = null;
    _runtime = false;
    _foreground = true;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final foreground = state == AppLifecycleState.resumed;
    if (foreground == _foreground) return;
    _foreground = foreground;
    if (!foreground) return;
    _reported = null;
    unawaited(_report());
    unawaited(reconcile());
    _engine?.wake();
  }

  @override
  bool accepts(DownloadTransferGlitch transfer) =>
      supported &&
      transfer.system &&
      transfer.id != 0 &&
      !transfer.files.any(
        (file) =>
            ExitRouteGlitch.of(file.headers) != null ||
            ExitRouteGlitch.loopback(Uri.tryParse(file.url)?.host ?? ''),
      );

  @override
  Future<void> transfer(
    DownloadTransferGlitch transfer,
    DownloadFetchGlitch fetch,
    void Function(double fraction) progress,
  ) async {
    switch (transfer.kind) {
      case 'images':
        if (transfer.archive != null) {
          final pages = transfer.files;
          return _hand(
            transfer,
            pages.every((page) => verifiedDownloadImageGlitch(page) != null)
                ? const []
                : pages,
            'image',
            0,
            progress,
          );
        }
        final pending = [
          for (final page in transfer.files)
            if (verifiedDownloadImageGlitch(page) == null) page,
        ];
        await _hand(
          transfer,
          pending,
          'image',
          transfer.files.length - pending.length,
          progress,
        );
      case 'video' || 'file':
        final page = transfer.files.single;
        final output = File(page.fileName!);
        if (output.existsSync() && verifiedDownloadFile(page, output)) return;
        await _hand(transfer, [page], transfer.kind, 0, progress);
      case 'hls':
        await _hls(transfer, fetch, progress);
      default:
        throw DownloadFatalGlitch('Unknown transfer kind ${transfer.kind}');
    }
  }

  Future<Map<String, dynamic>?> _status(DownloadTransferGlitch transfer) async {
    final status = await channel.invokeMapMethod<String, dynamic>('status', {
      'id': '${transfer.id}',
    });
    if (status == null) return null;
    if ((status['generation'] as int? ?? 0) == transfer.generation) {
      return status;
    }
    await channel.invokeMethod<void>('cancel', {
      'id': '${transfer.id}',
      'generation': status['generation'] ?? 0,
    });
    return null;
  }

  Future<void> _hand(
    DownloadTransferGlitch transfer,
    List<PageUrl> pending,
    String kind,
    int alreadyDone,
    void Function(double fraction) progress, {
    bool archive = true,
    Map<String, Object?>? merge,
  }) async {
    var status = await _status(transfer);
    if (status == null) {
      if (pending.isEmpty) return;
      status = await channel.invokeMapMethod<String, dynamic>('enqueue', {
        'id': '${transfer.id}',
        'generation': transfer.generation,
        'title': transfer.title,
        'series': transfer.series,
        'alreadyDone': alreadyDone,
        'wifiOnly': transfer.wifiOnly,
        'pages': [
          for (final page in pending) {...page.toJson(), 'kind': kind},
        ],
        if (archive && transfer.archive != null)
          'archive': {
            'path': transfer.archive!.path,
            'directory': transfer.archive!.directory,
            'comicInfo': ?transfer.archive!.comicInfo,
          },
        'merge': ?merge,
      });
    }
    if (status == null) throw StateError('Background download state missing');
    if (status['error'] != null || status['state'] == 'failed') {
      await channel.invokeMethod<void>('cancel', {
        'id': '${transfer.id}',
        'generation': transfer.generation,
      });
      final code = status['httpStatus'] as int?;
      final message = '${status['error'] ?? 'Background download failed'}';
      if (code != null &&
          code >= 400 &&
          code < 500 &&
          code != 408 &&
          code != 429) {
        throw DownloadRetryGlitch(message, refresh: true);
      }
      throw StateError(message);
    }
    if (status['state'] == 'complete') return;
    final total = (status['total'] as int? ?? 0);
    if (total > 0) {
      progress(((status['progress'] as num?)?.toDouble() ?? 0) / total);
    }
    throw const DownloadHandedGlitch();
  }

  Future<void> _hls(
    DownloadTransferGlitch transfer,
    DownloadFetchGlitch fetch,
    void Function(double fraction) progress,
  ) async {
    final page = transfer.files.single;
    final output = File(page.fileName!);
    if (output.existsSync() && verifiedDownloadFile(page, output)) return;
    final temp = transfer.temp!;
    final manifest = File(p.join(temp.path, 'manifest-glitch.json'));
    if (await _status(transfer) == null || !manifest.existsSync()) {
      final overrides = HlsKeyGlitch(page.headers ?? const {});
      final plain = page.headers == null ? null : overrides.headers;
      final playlist = await prepareHlsGlitch(
        fetch,
        page.url,
        plain,
        overrides,
      );
      await bindHlsSegmentsGlitch(temp, playlist.fingerprint);
      final entries = <Map<String, String?>>[];
      final pending = <PageUrl>[];
      for (var index = 0; index < playlist.segments.length; index++) {
        final segment = playlist.segments[index];
        final key = playlist.keys[segment.keyUrl];
        entries.add({
          'key': key == null ? null : base64Encode(key),
          'iv': key == null ? null : base64Encode(hlsSegmentIvGlitch(segment)),
        });
        final file = hlsSegmentFileGlitch(temp, index);
        final raw = File('${file.path}.raw');
        if ((file.existsSync() && file.lengthSync() > 0) ||
            (raw.existsSync() && raw.lengthSync() > 0)) {
          continue;
        }
        pending.add(PageUrl(segment.url, headers: plain, fileName: raw.path));
      }
      final merge = <String, Object?>{
        'output': output.path,
        'directory': temp.path,
        'url': page.url,
        'segments': [
          for (var index = 0; index < entries.length; index++)
            if (hlsSegmentFileGlitch(temp, index) case final file
                when file.existsSync() && file.lengthSync() > 0)
              {'name': p.basename(file.path)}
            else
              {
                'name':
                    '${p.basename(hlsSegmentFileGlitch(temp, index).path)}.raw',
                'key': entries[index]['key'],
                'iv': entries[index]['iv'],
              },
        ],
      };
      final staged = File('${manifest.path}.part');
      await staged.writeAsString(jsonEncode(entries), flush: true);
      await staged.rename(manifest.path);
      await _hand(
        transfer,
        pending,
        'file',
        playlist.segments.length - pending.length,
        (fraction) => progress(fraction * 0.95),
        archive: false,
        merge: merge,
      );
    } else {
      await _hand(
        transfer,
        const [],
        'file',
        0,
        (fraction) => progress(fraction * 0.95),
        archive: false,
      );
    }
    if (output.existsSync() && verifiedDownloadFile(page, output)) return;
    final entries = jsonDecode(await manifest.readAsString()) as List;
    await assembleHlsGlitch(
      temp: temp,
      output: output,
      segments: [
        for (final entry in entries.cast<Map>())
          (
            key: entry['key'] == null
                ? null
                : base64Decode(entry['key'] as String),
            iv: entry['iv'] == null
                ? null
                : base64Decode(entry['iv'] as String),
          ),
      ],
      onProgress: (fraction) => progress(0.95 + fraction * 0.05),
    );
    await writeDownloadReceipt(page, output);
  }

  Future<void> completed(int id) => _send('ack', id);

  Future<void> cancelled(int id) => _send('cancel', id);

  Future<void> pauseAll() => _each('pause');

  Future<void> resumeAll() => _each('resume');

  Future<void> _send(String method, int id, [int? generation]) async {
    if (!supported) return;
    try {
      await channel.invokeMethod<void>(method, {
        'id': '$id',
        'generation': ?generation,
      });
    } on PlatformException {
      return;
    } on MissingPluginException {
      return;
    }
  }

  Future<void> _each(String method) async {
    for (final record in await _snapshot()) {
      await _send(method, int.tryParse('${record['id']}') ?? -1);
    }
  }

  Future<List<Map<dynamic, dynamic>>> _snapshot() async {
    if (!supported) return const [];
    try {
      final raw = await channel.invokeListMethod<dynamic>('snapshot');
      return [
        for (final item in raw ?? const [])
          if (item is Map) item,
      ];
    } on PlatformException {
      return const [];
    } on MissingPluginException {
      return const [];
    }
  }

  Future<void> reconcile() async {
    final engine = _engine;
    if (engine == null) return;
    if (_reconciling) {
      _again = true;
      return;
    }
    _reconciling = true;
    try {
      do {
        _again = false;
        for (final record in await _snapshot()) {
          if (!identical(engine, _engine)) return;
          final id = int.tryParse('${record['id']}');
          if (id == null) continue;
          final generation = record['generation'] as int? ?? 0;
          final row = engine.store.row(id);
          if (row == null) {
            await _send('cancel', id, generation);
            continue;
          }
          if (row.isDownload == true) {
            await _send('ack', id, generation);
            continue;
          }
          if (DownloadStageGlitch.of(row) != DownloadStageGlitch.handed ||
              generation != row.generation) {
            continue;
          }
          final total = record['total'] as int? ?? 0;
          if (total > 0) {
            await engine.store.progress(
              id,
              row.generation,
              (((record['progress'] as num?)?.toDouble() ?? 0) * 100 / total)
                  .floor(),
            );
          }
          if (record['state'] != 'transferring' || record['error'] != null) {
            if (!identical(engine, _engine)) return;
            await engine.returned(id, row.generation);
          }
        }
      } while (_again && identical(engine, _engine));
    } finally {
      _reconciling = false;
      if (_again) unawaited(reconcile());
    }
  }

  Future<void> _report() async {
    final engine = _engine;
    if (engine == null || (!_foreground && !_runtime)) return;
    final pending = engine.queue.value.pending;
    final remaining = pending.length - engine.queue.value.idle;
    final waiting = <String>[], handed = <String>[];
    for (final id in pending) {
      if (engine.store.row(id) case final row?) {
        (DownloadStageGlitch.of(row) == DownloadStageGlitch.handed
                ? handed
                : waiting)
            .add('$id');
      }
    }
    final signature =
        '${waiting.join(',')}/$remaining/${pending.length}/${handed.join(',')}';
    if (signature == _reported) return;
    _reported = signature;
    try {
      await channel.invokeMethod<void>('queue', {'ids': waiting});
      if (!identical(engine, _engine)) return;
      if (handed.length > 1) {
        await channel.invokeMethod<void>('reorder', {'ids': handed});
      }
      if (!identical(engine, _engine)) return;
      final runtime =
          await channel.invokeMethod<bool>('preparation', {
            'remaining': remaining,
            'total': pending.length,
          }) ==
          true;
      if (identical(engine, _engine)) _runtime = runtime;
    } on PlatformException {
      return;
    } on MissingPluginException {
      return;
    }
  }
}
