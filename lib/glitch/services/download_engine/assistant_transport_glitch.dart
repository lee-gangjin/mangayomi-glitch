import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:mangayomi/glitch/eval/mihon/text_page_glitch.dart';
import 'package:mangayomi/glitch/services/translate/delegated_image_glitch.dart';
import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:mangayomi/glitch/models/download_job_glitch.dart';
import 'package:mangayomi/glitch/services/download_manager/download_receipt_glitch.dart';
import 'package:mangayomi/glitch/services/file_setting_glitch.dart';
import 'package:mangayomi/glitch/services/http/hls_key_glitch.dart';
import 'package:mangayomi/glitch/services/http/sni_fragment_glitch.dart';
import 'package:mangayomi/glitch/services/translate/assistant_client_glitch.dart';
import 'package:mangayomi/glitch/services/translate/assistant_ocr_glitch.dart';
import 'package:mangayomi/glitch/services/upscale/remote_upscale_glitch.dart';
import 'package:mangayomi/glitch/services/wireguard/exit_route_glitch.dart';
import 'package:mangayomi/models/page.dart';
import 'package:mangayomi/utils/log/logger.dart';
import 'package:path/path.dart' as p;

import 'engine_glitch.dart';
import 'fetch_glitch.dart';
import 'hls_glitch.dart';
import 'transport_glitch.dart';

class DownloadAssistantGlitch {
  DownloadAssistantGlitch._();

  static final store = FileSettingGlitch<bool>(
    'glitch_download_assistant',
    false,
    decodeBoolFileGlitch,
  );

  static bool get current => store.current;
  static Future<void> load() => store.load();
}

String downloadAssistantKeyGlitch(String identity, String url) =>
    sha1.convert(utf8.encode('$identity|$url')).toString();

class _DeclinedGlitch implements Exception {
  const _DeclinedGlitch(this.reason);
  final String reason;
}

class AssistantDownloadTransportGlitch implements DownloadTransportGlitch {
  AssistantDownloadTransportGlitch({
    required this.fallbacks,
    this.config = _config,
    this.enabled = _enabled,
    this.log = _log,
    this.network = assistantNetworkGlitch,
    this.loopback = ExitRouteGlitch.loopback,
    this.interval = const Duration(seconds: 3),
  });

  final List<DownloadTransportGlitch> Function() fallbacks;
  final RemoteUpscaleConfigGlitch Function() config;
  final bool Function() enabled;
  final void Function(String message) log;
  final Map<String, Object?>? Function() network;
  final bool Function(String host) loopback;
  final Duration interval;
  final delegated = ValueNotifier<Set<int>>(const {});
  final _declined = <int, (int, String, String)>{};
  final _watch = <int, (String, int)>{};
  final _jobs =
      <
        int,
        ({RemoteUpscaleConfigGlitch settings, String key, List<String> urls})
      >{};
  DownloadEngineGlitch? _engine;
  HttpClient? _client;

  Timer? _timer;
  bool _polling = false;
  static const pollConcurrency = 6;
  Set<String>? _kinds;
  String _networkWarned = '';
  String _health = '';
  List<String> _missing = const [];
  (String, String)? _missingLogged;
  (String, String)? _probedFor;
  DateTime _probedAt = DateTime.fromMillisecondsSinceEpoch(0);
  ((String, String), Future<Set<String>>)? _probing;

  static RemoteUpscaleConfigGlitch _config() =>
      RemoteUpscaleConfigStoreGlitch.current;
  static bool _enabled() => DownloadAssistantGlitch.current;
  static void _log(String message) =>
      AppLogger.log(message, logLevel: LogLevel.warning);

  HttpClient? get _foregroundClient {
    if (_engine?.held == true) throw const DownloadCancelledGlitch();
    if (!Platform.isIOS) return null;
    return _client ??= HttpClient()
      ..connectionTimeout = const Duration(seconds: 15);
  }

  void suspend() {
    _client?.close(force: true);
    _client = null;
    _probing = null;
  }

  void attach(DownloadEngineGlitch engine) => _engine = engine;

  void retainPending(Set<int> ids) {
    _declined.removeWhere((id, _) => !ids.contains(id));
  }

  void detach([DownloadEngineGlitch? owner]) {
    if (owner != null && !identical(owner, _engine)) return;
    suspend();
    _declined.clear();
    _timer?.cancel();
    _timer = null;
    _engine = null;
  }

  bool get delegating => enabled() && config().url.trim().isNotEmpty;

  @override
  bool accepts(DownloadTransferGlitch transfer) {
    final settings = config();
    if (!enabled() ||
        settings.url.trim().isEmpty ||
        transfer.id == 0 ||
        _declined[transfer.id] ==
            (transfer.generation, settings.url, settings.token) ||
        !const {'video', 'hls', 'images'}.contains(transfer.kind) ||
        transfer.files.isEmpty ||
        transfer.files.any((page) => isMihonTextPageGlitch(page.url))) {
      return false;
    }
    final page = transfer.files.first;
    final uri = Uri.tryParse(page.url);
    if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) {
      return false;
    }
    if (loopback(uri.host)) return _skip(transfer, 'loopback origin');
    try {
      final exit = ExitRouteGlitch.of(page.headers);
      return exit == null ||
          exit == exitAssistantGlitch ||
          _skip(transfer, 'exit $exit');
    } on FormatException {
      return _skip(transfer, 'exit marker unreadable');
    }
  }

  bool _skip(DownloadTransferGlitch transfer, String why) {
    log('Glitch Assistant skipped ${transfer.title}: $why');
    return false;
  }

  @override
  Future<void> transfer(
    DownloadTransferGlitch transfer,
    DownloadFetchGlitch fetch,
    void Function(double fraction) progress,
  ) async {
    final page = transfer.files.first;
    final images = transfer.kind == 'images';
    final output = File(
      images
          ? p.join(p.dirname(page.fileName!), '.glitch-assistant.zip')
          : page.fileName!,
    );
    if (images
        ? transfer.files.every(
            (page) => verifiedDownloadImageGlitch(page) != null,
          )
        : verifiedDownloadVideoGlitch(transfer.receiptPage)) {
      return;
    }
    final settings = config();
    if (!await _supported(settings, transfer.kind)) {
      _skip(
        transfer,
        _health.isEmpty ? 'no ${transfer.kind} jobs' : 'health $_health',
      );
      return _forward(transfer, fetch, progress);
    }
    final delegatedContext = transfer.translate?.delegated;
    final descriptor = delegatedContext == null
        ? null
        : await delegatedContext.prepare(
            '${transfer.id}:${transfer.identity}',
            transfer.generation,
            transfer.files.map((f) => f.url).toList(),
          );
    final key =
        descriptor?['key'] as String? ??
        downloadAssistantKeyGlitch(
          transfer.identity,
          images
              ? sha1
                    .convert(
                      utf8.encode(transfer.files.map((f) => f.url).join('\n')),
                    )
                    .toString()
              : transfer.receiptPage.url,
        );
    final result = PageUrl(
      _endpoint(settings, '$key/result').toString(),
      headers: _auth(settings),
      fileName: output.path,
    );
    final subtitles = _subtitles(transfer);
    if (images
        ? verifiedDownloadFile(result, output)
        : verifiedDownloadVideoGlitch(result)) {
      if (images) await _unpack(transfer, output, settings, key);
      await _finish(
        transfer.id,
        settings,
        key,
        subtitles,
        delegated: delegatedContext,
        descriptor: descriptor,
      );
      return;
    }
    if (network() != null && !await _supported(settings, 'network')) {
      _networkLog(settings);
    }
    final translate =
        transfer.translate != null &&
        await _supported(settings, 'post:translate');
    if (transfer.translate != null && !translate) {
      _translateLog(transfer, 'assistant without post:translate');
    }
    if (translate && _missing.isNotEmpty && _missingLogged != _probedFor) {
      _missingLogged = _probedFor;
      log(
        'Glitch Assistant translate: ${_missing.join(' and ')} not installed',
      );
    }
    final Map<String, dynamic> status;
    try {
      if (fetch.cancelled()) throw const DownloadCancelledGlitch();
      var existing = await _status(settings, key);
      if (existing != null && existing['state'] == 'failed') {
        await _delete(settings, key);
        _failed(existing);
      }
      if (existing != null && translate && existing['post'] == null) {
        final stale = existing['state'] != 'complete';
        _translateLog(
          transfer,
          'job registered without translate${stale ? ', registering again' : ''}',
        );
        if (stale) {
          await _delete(settings, key);
          existing = null;
        }
      }
      status =
          existing ??
          await _register(
            settings,
            key,
            transfer,
            fetch,
            translate,
            descriptor: descriptor,
          );
    } on _DeclinedGlitch catch (declined) {
      log('Glitch Assistant declined ${transfer.title}: ${declined.reason}');
      if (fetch.cancelled()) throw const DownloadCancelledGlitch();
      _declined[transfer.id] = (
        transfer.generation,
        settings.url,
        settings.token,
      );
      return _forward(transfer, fetch, progress);
    }
    if (status['state'] == 'complete') {
      if (status['post'] case {'error': final String error} when error != '') {
        AppLogger.log(
          'Glitch Assistant translate: $error',
          logLevel: LogLevel.warning,
        );
      }
      await _forward(
        _resultTransfer(transfer, result),
        fetch,
        (fraction) => progress(0.9 + fraction * 0.1),
      );
      if (images) await _unpack(transfer, output, settings, key);
      await _finish(
        transfer.id,
        settings,
        key,
        subtitles,
        delegated: delegatedContext,
        descriptor: descriptor,
      );
      return;
    }
    progress(_fraction(status) * 0.9);
    if (fetch.cancelled()) throw const DownloadCancelledGlitch();
    _watch[transfer.id] = (key, transfer.generation);
    _publish();
    _timer ??= Timer.periodic(interval, (_) => unawaited(poll()));
    throw const DownloadHandedGlitch();
  }

  void _publish() {
    final previous = delegated.value;
    if (previous.length != _watch.length ||
        !previous.every(_watch.containsKey)) {
      delegated.value = {..._watch.keys};
    }
  }

  Future<void> poll() async {
    final engine = _engine;
    if (engine == null || _polling || engine.held || engine.paused) return;
    _polling = true;
    try {
      final settings = config();
      final entries = _watch.entries.toList();
      for (var i = 0; i < entries.length; i += pollConcurrency) {
        if (engine.held || engine.paused) break;
        await Future.wait(
          entries
              .skip(i)
              .take(pollConcurrency)
              .map((entry) => _pollOne(engine, settings, entry)),
        );
      }
    } finally {
      _polling = false;
      _publish();
      if (_watch.isEmpty) {
        _timer?.cancel();
        _timer = null;
      }
    }
  }

  Future<void> _pollOne(
    DownloadEngineGlitch engine,
    RemoteUpscaleConfigGlitch settings,
    MapEntry<int, (String, int)> entry,
  ) async {
    final MapEntry(key: id, value: (key, generation)) = entry;
    if (!identical(_engine, engine) || _watch[id] != entry.value) return;
    final row = engine.store.row(id);
    if (row == null || row.generation != generation) {
      _watch.remove(id);
      if (row == null) await _delete(settings, key);
      return;
    }
    final stage = DownloadStageGlitch.of(row);
    if (stage == DownloadStageGlitch.transferring) return;
    if (stage != DownloadStageGlitch.handed) {
      _watch.remove(id);
      return;
    }
    Map<String, dynamic>? status;
    try {
      status = await _status(settings, key);
    } catch (_) {
      status = null;
    }
    if (!identical(_engine, engine) || _watch[id] != entry.value) return;
    if (engine.held || engine.paused) return;
    final state = status?['state'];
    if (status == null || state == 'complete' || state == 'failed') {
      _watch.remove(id);
      await engine.returned(id, generation);
      return;
    }
    final percent = (_fraction(status) * 90).floor();
    if (row.succeeded != percent) {
      await engine.store.progress(id, generation, percent);
    }
  }

  Future<Uint8List?> subtitle(int id, String url) async {
    final job = _jobs[id];
    final index = job?.urls.indexOf(url) ?? -1;
    if (job == null || index < 0) return null;
    final address = _endpoint(job.settings, '${job.key}/subtitle/$index');
    for (var attempt = 0; attempt < 3; attempt++) {
      try {
        final (code, bytes) = await _send('GET', address, job.settings);
        if (code == 200) return bytes;
        if (code != 409) return null;
      } catch (_) {
        return null;
      }
      await Future<void>.delayed(const Duration(seconds: 2));
    }
    return null;
  }

  Future<void> release(int id) async {
    final job = _jobs.remove(id);
    if (job != null) await _delete(job.settings, job.key);
  }

  Future<void> _finish(
    int id,
    RemoteUpscaleConfigGlitch settings,
    String key,
    List<({String label, String url})> subtitles, {
    DelegatedImageGlitch? delegated,
    Map<String, dynamic>? descriptor,
  }) async {
    if (delegated != null && descriptor != null) {
      unawaited(delegated.importAll(descriptor));
      return;
    }
    if (subtitles.isEmpty) return _delete(settings, key);
    _jobs[id] = (
      settings: settings,
      key: key,
      urls: [for (final track in subtitles) track.url],
    );
  }

  static List<({String label, String url})> _subtitles(
    DownloadTransferGlitch transfer,
  ) => [
    for (final track in transfer.subtitles.take(32))
      if (track.headers == null &&
          (track.label?.trim() ?? '').isNotEmpty &&
          (track.file?.trim() ?? '').startsWith('http'))
        (label: track.label!.trim(), url: track.file!.trim()),
  ];

  Future<void> _unpack(
    DownloadTransferGlitch transfer,
    File zip,
    RemoteUpscaleConfigGlitch settings,
    String key,
  ) async {
    try {
      final input = InputFileStream(zip.path);
      try {
        await _extract(transfer, input);
      } finally {
        await input.close();
      }
    } catch (error) {
      _remove(zip);
      await _delete(settings, key);
      if (error is DownloadFaultGlitch) rethrow;
      throw DownloadRetryGlitch('Glitch Assistant archive: $error');
    }
    _remove(zip);
  }

  static Future<void> _extract(
    DownloadTransferGlitch transfer,
    InputFileStream input,
  ) async {
    final entries =
        ZipDecoder()
            .decodeStream(input)
            .files
            .where(
              (file) =>
                  file.isFile &&
                  !p.basename(file.name).startsWith('.') &&
                  !file.name.endsWith('.json'),
            )
            .toList()
          ..sort((a, b) => a.name.compareTo(b.name));
    if (entries.length != transfer.files.length) {
      throw const FormatException('Page count mismatch');
    }
    for (var index = 0; index < entries.length; index++) {
      final bytes = entries[index].readBytes()!;
      entries[index].clear();
      await storeDownloadedPageGlitch(transfer.files[index], bytes);
    }
  }

  static void _remove(File zip) {
    for (final file in [zip, File('${zip.path}.complete-glitch')]) {
      try {
        if (file.existsSync()) file.deleteSync();
      } catch (_) {}
    }
  }

  void _networkLog(RemoteUpscaleConfigGlitch settings) {
    final signature = '${settings.url}|${settings.token}';
    if (_networkWarned == signature) return;
    _networkWarned = signature;
    log(
      'Glitch Assistant: assistant without network settings, '
      'SNI-blocked hosts fall back to the phone',
    );
  }

  void _translateLog(DownloadTransferGlitch transfer, String why) =>
      log('Glitch Assistant translate: ${transfer.title}: $why');

  Never _failed(Map<String, dynamic> status) {
    final code = status['http_status'] as int?;
    final error = '${status['error'] ?? 'failed'}';
    if ((code != null &&
            code >= 400 &&
            code < 500 &&
            !const {401, 403, 429, 451}.contains(code)) ||
        error == 'hls_segment_markup') {
      throw DownloadRetryGlitch('Glitch Assistant: $error', refresh: true);
    }
    throw _DeclinedGlitch(code == null ? error : '$error (HTTP $code)');
  }

  Future<void> _forward(
    DownloadTransferGlitch transfer,
    DownloadFetchGlitch fetch,
    void Function(double fraction) progress,
  ) async {
    final next = fallbacks().firstWhere(
      (candidate) => !identical(candidate, this) && candidate.accepts(transfer),
      orElse: () => throw const DownloadFatalGlitch('No transport available'),
    );
    await next.transfer(transfer, fetch, progress);
  }

  static DownloadTransferGlitch _resultTransfer(
    DownloadTransferGlitch transfer,
    PageUrl result,
  ) => DownloadTransferGlitch(
    kind: transfer.kind == 'images' ? 'file' : 'video',
    files: [result],
    temp: transfer.temp,
    id: transfer.id,
    generation: transfer.generation,
    title: transfer.title,
    identity: transfer.identity,
  );

  Future<Map<String, dynamic>> _register(
    RemoteUpscaleConfigGlitch settings,
    String key,
    DownloadTransferGlitch transfer,
    DownloadFetchGlitch fetch,
    bool translate, {
    Map<String, dynamic>? descriptor,
  }) async {
    final page = transfer.files.first;
    var url = page.url;
    if (transfer.kind == 'hls') {
      final playlist = await loadHlsGlitch(
        fetch,
        url,
        HlsKeyGlitch.strip(page.headers),
      );
      if (playlist.audio.isNotEmpty) {
        throw const _DeclinedGlitch('separate HLS audio');
      }
      url = playlist.url;
    }
    if (fetch.cancelled()) throw const DownloadCancelledGlitch();
    final (code, body) = await _json(
      'PUT',
      _endpoint(settings, key),
      settings,
      {
        'kind': transfer.kind,
        if (transfer.kind == 'images')
          'urls': [for (final file in transfer.files) file.url]
        else
          'url': url,
        'headers': ExitRouteGlitch.strip(page.headers) ?? const {},
        'network': ?network(),
        if (transfer.translate case final post? when translate)
          'post': {
            'translate': descriptor == null
                ? {
                    'source': post.source,
                    'target': post.target,
                    'series': assistantNameGlitch(post.series),
                    'chapter': assistantNameGlitch(post.chapter),
                  }
                : {
                    ...(descriptor['descriptor'] as Map)['post'] as Map,
                    'descriptor_fingerprint': descriptor['fingerprint'],
                  },
          },
        if (_subtitles(transfer) case final subtitles when subtitles.isNotEmpty)
          'subtitles': [
            for (final track in subtitles)
              {'label': track.label, 'url': track.url},
          ],
        'title': transfer.title,
      },
    );
    _check(code, body);
    if (body == null) {
      throw const FormatException('Glitch Assistant sent an unreadable answer');
    }
    return body;
  }

  Future<Map<String, dynamic>?> _status(
    RemoteUpscaleConfigGlitch settings,
    String key,
  ) async {
    final (code, body) = await _json('GET', _endpoint(settings, key), settings);
    if (code == 404) return null;
    _check(code, body);
    return body;
  }

  Future<void> _delete(RemoteUpscaleConfigGlitch settings, String key) async {
    try {
      await _json('DELETE', _endpoint(settings, key), settings);
    } catch (_) {}
  }

  Future<bool> _supported(RemoteUpscaleConfigGlitch settings, String kind) {
    final signature = (settings.url, settings.token);
    final known = _kinds;
    if (known != null &&
        _probedFor == signature &&
        (known.contains(kind) ||
            DateTime.now().difference(_probedAt) <
                const Duration(seconds: 60))) {
      return Future.value(known.contains(kind));
    }
    var pending = _probing;
    if (pending == null || pending.$1 != signature) {
      late final Future<Set<String>> result;
      result = _probe(settings)
          .then((value) {
            if (identical(_probing?.$2, result)) {
              _kinds = value.$1;
              _health = value.$2;
              _missing = value.$3;
              _probedFor = signature;
              _probedAt = DateTime.now();
            }
            return value.$1;
          })
          .whenComplete(() {
            if (identical(_probing?.$2, result)) _probing = null;
          });
      pending = _probing = (signature, result);
    }
    return pending.$2.then((kinds) => kinds.contains(kind));
  }

  Future<(Set<String>, String, List<String>)> _probe(
    RemoteUpscaleConfigGlitch settings,
  ) async {
    try {
      final body = await assistantHealthGlitch(
        settings.url,
        settings.token,
        timeout: const Duration(seconds: 30),
        shared: _foregroundClient,
      );
      final jobs = body['download_jobs'];
      final missing = <String>[
        if (body['page_ocr'] == false) 'page OCR',
        if (body['translate'] == false) 'translation model',
      ];
      if (jobs is! Map) return (const <String>{}, '', missing);
      return (
        {
          ...switch (jobs['kinds']) {
            final List kinds => {for (final kind in kinds) '$kind'},
            _ => const {'video', 'hls'},
          },
          if (jobs['post'] case final List post)
            for (final name in post) 'post:$name',
          if (jobs['network'] == true) 'network',
        },
        '',
        missing,
      );
    } catch (error) {
      return (const <String>{}, '$error', const <String>[]);
    }
  }

  static void _check(int code, Map<String, dynamic>? body) {
    if (code >= 200 && code < 300) return;
    if (code == 429 || code >= 500) {
      throw HttpException('Glitch Assistant HTTP $code');
    }
    final reason = switch (body?['error']) {
      {'code': final name, 'message': final message} => ' $name: $message',
      {'code': final name} => ' $name',
      final String name => ' $name',
      _ => '',
    };
    throw _DeclinedGlitch('HTTP $code$reason');
  }

  Future<(int, Map<String, dynamic>?)> _json(
    String method,
    Uri url,
    RemoteUpscaleConfigGlitch settings, [
    Map<String, Object?>? body,
  ]) async {
    final (code, bytes) = await _send(method, url, settings, body);
    final decoded = bytes.isEmpty ? null : jsonDecode(utf8.decode(bytes));
    return (code, decoded is Map<String, dynamic> ? decoded : null);
  }

  Future<(int, Uint8List)> _send(
    String method,
    Uri url,
    RemoteUpscaleConfigGlitch settings, [
    Map<String, Object?>? body,
  ]) => assistantRequestGlitch(
    method,
    url,
    settings.token,
    body: body,
    shared: _foregroundClient,
  );

  static Map<String, String> _auth(RemoteUpscaleConfigGlitch settings) => {
    if (settings.token.isNotEmpty)
      HttpHeaders.authorizationHeader: 'Bearer ${settings.token}',
  };

  static Uri _endpoint(RemoteUpscaleConfigGlitch settings, String tail) =>
      remoteUpscaleEndpointGlitch(settings.url, 'v1/download/job/$tail');

  static double _fraction(Map<String, dynamic> status) {
    final total = (status['total'] as num?)?.toDouble() ?? 0;
    final size = (status['size'] as num?)?.toDouble() ?? 0;
    final fraction = total > 0
        ? ((status['done'] as num?)?.toDouble() ?? 0) / total
        : size > 0
        ? ((status['bytes'] as num?)?.toDouble() ?? 0) / size
        : 0.0;
    return fraction.clamp(0, 1).toDouble();
  }
}
