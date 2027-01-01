import 'package:mangayomi/services/download_manager/download_retry.dart';

import 'dart:async';
import 'dart:typed_data';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:mangayomi/utils/atomic_json.dart';
import 'package:crypto/crypto.dart';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/services/secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:mangayomi/services/live_sync/traffic_glitch.dart';
import 'package:mangayomi/services/live_sync/e2ee_devices_glitch.dart';
import 'package:http/io_client.dart';
import 'package:path_provider/path_provider.dart';

import 'device_name_glitch.dart';
import 'compressed_glitch.dart';
import 'diagnostics_glitch.dart';

const liveSyncProtocolGlitch = 3;
final _dartUserAgentGlitch =
    'Dart/${Platform.version.split('.').take(2).join('.')} (dart:io)';
String get liveSyncUserAgentGlitch =>
    'mangayomi/${LiveSyncDiagnosticsGlitch.version} $_dartUserAgentGlitch';
const defaultLiveSyncServerGlitch = 'https://livesync.espr.cloud';

class LiveSyncErrorGlitch implements Exception {
  const LiveSyncErrorGlitch(
    this.code, {
    this.retryAfter,
    this.missingLocalKey,
    this.httpStatus,
  });
  final String code;
  final Duration? retryAfter;
  final String? missingLocalKey;
  final int? httpStatus;
  @override
  String toString() => 'Live Sync: $code';
}

String normalizeLiveSyncServerGlitch(String value) {
  final text = value.trim();
  final uri = Uri.tryParse(
    text.isEmpty
        ? defaultLiveSyncServerGlitch
        : text.contains('://')
        ? text
        : 'https://$text',
  );
  if (uri == null ||
      !uri.hasAuthority ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty ||
      uri.hasQuery ||
      uri.hasFragment ||
      (uri.path.isNotEmpty && uri.path != '/') ||
      (uri.scheme != 'https' && uri.scheme != 'http')) {
    throw const LiveSyncErrorGlitch('invalid_server');
  }
  return uri.replace(path: '').toString();
}

bool isInsecureLiveSyncServerGlitch(String value) {
  final uri = Uri.tryParse(value.trim());
  if (uri == null || uri.scheme != 'http') return false;
  return uri.host != 'localhost' &&
      !(InternetAddress.tryParse(uri.host)?.isLoopback ?? false);
}

Uri liveSyncEventsUriGlitch(String server) {
  final uri = Uri.parse(
    '${normalizeLiveSyncServerGlitch(server)}/api/live/v3/events',
  );
  return uri.replace(scheme: uri.scheme == 'https' ? 'wss' : 'ws');
}

typedef ResetVerificationGlitch = ({String proof, String flow, int expires});

class LiveSyncSessionGlitch {
  LiveSyncSessionGlitch(this.server, this.data) {
    for (final key in [
      'account_id',
      'device_id',
      'email',
      'access_token',
      'refresh_token',
      'access_expires',
      'refresh_expires',
    ]) {
      if (data[key] is! String || (data[key] as String).isEmpty) {
        throw const LiveSyncErrorGlitch('invalid_response');
      }
    }
    DateTime.parse(data['access_expires'] as String);
    DateTime.parse(data['refresh_expires'] as String);
    if (data['api_key'] != null &&
        (data['api_key'] is! String ||
            !RegExp(r'^ls2_[A-Za-z0-9_-]{43}$')
                .hasMatch(data['api_key'] as String))) {
      throw const LiveSyncErrorGlitch('invalid_response');
    }
  }
  final String server;
  final Map<String, dynamic> data;
  String get accountId => data['account_id'] as String;
  String get deviceId => data['device_id'] as String;
  String get email => data['email'] as String;
  bool get isAdmin => data['is_admin'] == true;
  String get accessToken => (data['api_key'] ?? data['access_token']) as String;
  String get refreshToken => data['refresh_token'] as String;
  String get scope => jsonEncode([server, accountId, deviceId]);
  bool get needsRefresh =>
      data['api_key'] == null &&
      DateTime.parse(data['access_expires'] as String)
          .isBefore(DateTime.now().add(const Duration(seconds: 30)));
}

class LiveSyncStoreGlitch {
  LiveSyncStoreGlitch({
    Future<String?> Function()? read,
    Future<void> Function(String)? write,
    Future<bool> Function()? readMode,
    Future<void> Function(bool)? writeMode,
  }) : read = read ?? _readSecret,
       write = write ?? ((value) => _storage.write(key: _key, value: value)),
       readMode = readMode ?? _readMode,
       writeMode = writeMode ?? _writeMode;
  static const _storage = secureStorage;
  static const _key = 'glitch_live_sync_v1';
  final Future<String?> Function() read;
  final Future<void> Function(String) write;
  final Future<bool> Function() readMode;
  final Future<void> Function(bool) writeMode;

  static Future<String?> _readSecret() => _storage.read(key: _key);

  static Future<File> _modeFile() async => File(
    '${(await getApplicationSupportDirectory()).path}/glitch_live_sync_mode.json',
  );
  static Future<bool> _readMode() async {
    final file = await _modeFile();
    if (!await file.exists()) return false;
    final mode = jsonDecode(await file.readAsString());
    if (mode is! bool) throw const FormatException();
    return mode;
  }

  static Future<void> _writeMode(bool live) async {
    await writeJsonFileGlitch(await _modeFile(), live);
  }
}

List<int> _compress(List<int> bytes) => GZipCodec(level: 1).encode(bytes);

class LiveSyncApiGlitch {
  LiveSyncApiGlitch(this.client);
  final http.Client client;
  static Object? _decode(List<int> bytes) => jsonDecode(utf8.decode(bytes));

  Future<Map<String, dynamic>> request(
    String server,
    String path, {
    String method = 'POST',
    Map<String, dynamic> body = const {},
    String? token,
    int protocol = 3,
    Set<String> features = const {},
  }) async {
    if (protocol != 3) throw const LiveSyncErrorGlitch('incompatible_server');
    final abort = Completer<void>();
    final request = http.AbortableRequest(
      method,
      Uri.parse(
        '${normalizeLiveSyncServerGlitch(server)}/api/live/v$protocol/$path',
      ),
      abortTrigger: abort.future,
    )..followRedirects = false;
    request.headers['Content-Type'] = 'application/json';
    await LiveSyncDiagnosticsGlitch.ready;
    request.headers['User-Agent'] = liveSyncUserAgentGlitch;
    request.headers['X-Live-Sync-Features'] = {
      'lenient_identity',
      ...features,
    }.join(',');
    if (token != null) request.headers['Authorization'] = 'Bearer $token';
    if (method != 'GET') request.body = jsonEncode(body);
    if ((path == 'push' || path == 'replace-library') &&
        request.bodyBytes.length > 4096) {
      request.bodyBytes = await compute(_compress, request.bodyBytes);
      request.headers['Content-Encoding'] = 'gzip';
    }
    try {
      return await (() async {
        final response = await client.send(request);
        final buffer = BytesBuilder(copy: false);
        await for (final chunk in response.stream) {
          buffer.add(chunk);
          if (buffer.length > 16777216) {
            throw const LiveSyncErrorGlitch('invalid_response');
          }
        }
        final bytes = buffer.takeBytes();
        unawaited(
          LiveSyncTrafficStoreGlitch.add(
            request.bodyBytes.length,
            bytes.length,
          ),
        );
        final compressed =
            response.headers['content-encoding'] == 'gzip' &&
            bytes.length >= 2 &&
            bytes[0] == 31 &&
            bytes[1] == 139;
        final decoding = Stopwatch()..start();
        final result = compressed
            ? await compute(decodeLiveSyncCompressedGlitch, bytes)
            : bytes.length > 65536
            ? await compute(_decode, bytes)
            : _decode(bytes);
        if (bytes.length > 65536) {
          LiveSyncDiagnosticsGlitch.event(
            'response.decoded',
            counts: {
              'ms': decoding.elapsedMilliseconds,
              'received': bytes.length,
            },
          );
        }
        if (result is! Map<String, dynamic>) {
          throw const LiveSyncErrorGlitch('invalid_response');
        }
        if (response.statusCode < 200 || response.statusCode >= 300) {
          const known = {
            'invalid_request',
            'invalid_e2ee',
            'unauthorized',
            'refresh_reused',
            'invalid_credentials',
            'invalid_credentials_format',
            'invalid_password',
            'invalid_token',
            'rate_limited',
            'busy',
            'unavailable',
            'device_limit',
            'e2ee_conflict',
            'e2ee_busy',
            'cursor_expired',
            'snapshot_expired',
            'invalid_cursor',
            'invalid_page',
            'snapshot_limit',
            'identity_conflict',
            'mutation_id_reused',
            'request_too_large',
            'connection_limit',
            'passkey_unavailable',
            'passkey_failed',
            'passkey_expired',
            'library_replaced',
            'replacement_expired',
            'replacement_committed',
            'replacement_incomplete',
            'replacement_too_large',
            'invalid_replacement',
            'batch_sequence',
            'batch_id_reused',
            'batch_too_large',
            'invalid_batch',
            'invalid_device_name',
            'invalid_username',
            'username_exists',
            'reauthentication_required',
          };
          final code = result['error'];
          throw LiveSyncErrorGlitch(
            known.contains(code) ? code as String : 'request_failed',
            httpStatus: response.statusCode,
            retryAfter: switch (parseRetryAfter(response.headers['retry-after'])
                ?.inSeconds) {
              final seconds? => Duration(seconds: seconds.clamp(1, 3600)),
              null when response.statusCode == 429 => const Duration(
                seconds: 30,
              ),
              null => null,
            },
          );
        }
        return result;
      })().timeout(
        Duration(
          seconds: path == 'replace-library' && body['action'] == 'commit'
              ? 300
              : path == 'snapshot'
              ? 60
              : 20,
        ),
      );
    } on LiveSyncErrorGlitch {
      rethrow;
    } catch (_) {
      throw const LiveSyncErrorGlitch('network_error');
    } finally {
      if (!abort.isCompleted) abort.complete();
    }
  }

  Future<Map<String, dynamic>> handshake(String server) async {
    final info = await request(server, 'info', method: 'GET');
    if (info['protocol'] != liveSyncProtocolGlitch ||
        info['capabilities'] is! List ||
        !(info['capabilities'] as List).contains('accounts') ||
        !(info['capabilities'] as List).contains('sync_v3')) {
      throw const LiveSyncErrorGlitch('incompatible_server');
    }
    return info;
  }
}

class LiveSyncStateGlitch {
  const LiveSyncStateGlitch({
    this.loaded = false,
    this.busy = false,
    this.liveSelected = false,
    this.session,
    this.error,
    this.devices = const [],
  });
  final bool loaded, busy, liveSelected;
  final LiveSyncSessionGlitch? session;
  final String? error;
  final List<Map<String, dynamic>> devices;
}

final liveSyncStoreProviderGlitch = Provider((ref) => LiveSyncStoreGlitch());
final liveSyncApiProviderGlitch = Provider((ref) {
  final client = IOClient(HttpClient()..autoUncompress = false);
  ref.onDispose(client.close);
  return LiveSyncApiGlitch(client);
});
final liveSyncAccountProviderGlitch =
    NotifierProvider<LiveSyncAccountGlitch, LiveSyncStateGlitch>(
      LiveSyncAccountGlitch.new,
    );

typedef LiveSyncOverviewGlitch = ({
  String version,
  int works,
  int chapters,
  int read,
});

final liveSyncOverviewProviderGlitch = FutureProvider.autoDispose
    .family<LiveSyncOverviewGlitch, String>((ref, scope) async {
      final currentScope = ref.watch(
        liveSyncAccountProviderGlitch.select((state) => state.session?.scope),
      );
      if (currentScope != scope) {
        throw const LiveSyncErrorGlitch('unauthorized');
      }
      final session = ref.read(liveSyncAccountProviderGlitch).session!;
      final responses = await Future.wait([
        ref.read(liveSyncApiProviderGlitch).handshake(session.server),
        ref
            .read(liveSyncAccountProviderGlitch.notifier)
            .request(scope, 'summary'),
      ]);
      final summary = responses[1];
      for (final key in ['library_works', 'synced_chapters', 'read_chapters']) {
        if (summary[key] is! int || (summary[key] as int) < 0) {
          throw const LiveSyncErrorGlitch('invalid_response');
        }
      }
      final version = responses[0]['version'];
      return (
        version: version is String && version.trim().isNotEmpty
            ? version.trim()
            : '—',
        works: summary['library_works'] as int,
        chapters: summary['synced_chapters'] as int,
        read: summary['read_chapters'] as int,
      );
    }, retry: (_, _) => null);

class LiveSyncAccountGlitch extends Notifier<LiveSyncStateGlitch> {
  late Future<void> ready;
  bool _storageFailed = false;
  bool _modeFailed = false;
  Timer? _storageRetry;
  int _storageAttempt = 0;
  String? _checkedServer;
  Set<String> _capabilities = {};
  int get syncProtocol => 3;
  bool get supportsMangaUpscale => _capabilities.contains('manga_upscale');
  bool get supportsDetailVisibility =>
      _capabilities.contains('detail_visibility');
  bool get supportsLibraryUpdate => _capabilities.contains('library_update');
  bool get supportsLenientIdentity =>
      _capabilities.contains('lenient_identity');
  bool get supportsProgressDelta => _capabilities.contains('progress_delta_v1');
  bool get supportsFieldDelta => _capabilities.contains('field_delta_v1');
  bool get supportsE2eeStateKnown =>
      _capabilities.contains('e2ee_state_known_v1');
  bool get supportsSnapshotKinds => _capabilities.contains('snapshot_kinds_v1');
  bool get supportsCompactReceipt =>
      _capabilities.contains('compact_receipt_v1');
  bool get supportsSocketChanges => _capabilities.contains('ws_changes_v1');
  bool get supportsLibraryReplace => _capabilities.contains('library_replace');
  bool get supportsExtensionPreferences =>
      _capabilities.contains('extension_preferences');
  bool get supportsTitleReaderSettings =>
      _capabilities.contains('title_reader_settings');
  bool get supportsPageTranslate => _capabilities.contains('page_translate');

  bool get supportsRemoteUpscale => _capabilities.contains('remote_upscale');
  bool get supportsReaderKeys => _capabilities.contains('reader_keys');
  bool get supportsExtensionVersions =>
      _capabilities.contains('extension_versions');

  bool get supportsE2eeResetPasskey =>
      supportsE2eeReset &&
      _capabilities.contains('passkeys') &&
      _capabilities.contains('e2ee_reset_passkey_v1');
  bool get supportsE2eeReset =>
      supportsE2eeDevices && _capabilities.contains('e2ee_reset_v1');
  bool get supportsE2eeDevices =>
      _capabilities.contains(e2eeSasGlitch) &&
      _capabilities.contains(e2eeVaultDomainGlitch);
  bool get supportsClientSettings => _capabilities.contains('client_settings');

  bool get supportsSettingsGroups => _capabilities.contains('settings_groups');
  bool get supportsExtendedSettings =>
      supportsSettingsGroups && _capabilities.contains('extended_settings');
  bool get supportsBrowseLayout =>
      supportsSettingsGroups && _capabilities.contains('browse_layout');

  bool get supportsSettings2 =>
      supportsSettingsGroups && _capabilities.contains('glitch_settings_2');

  bool get supportsExtensionUpscale =>
      supportsSettings2 && _capabilities.contains('extension_upscale');
  bool get supportsReaderBothEdges =>
      supportsExtendedSettings && _capabilities.contains('reader_both_edges');
  bool get supportsExtensionReading =>
      supportsSettings2 && _capabilities.contains('extension_reading');
  bool get supportsExtensionExit =>
      supportsSettings2 && _capabilities.contains('extension_exit');
  bool get supportsSettingEntries =>
      supportsSettings2 && _capabilities.contains('setting_entries');
  bool get supportsBrowsePins =>
      supportsSettingEntries &&
      supportsExtendedSettings &&
      _capabilities.contains('browse_pins');

  Future<void> negotiate({bool refresh = false}) async {
    await ready;
    await _exclusive(() async {
      final session = state.session;
      if (session == null) throw const LiveSyncErrorGlitch('unauthorized');
      if (refresh) _checkedServer = null;
      await _checkServer(session.server);
    });
  }

  Future<void> withSecretSession(String scope, Future<void> Function() write) =>
      _exclusive(() async {
        if (state.session?.scope != scope || _storageFailed) {
          throw const LiveSyncErrorGlitch('session_changed');
        }
        await write();
      });

  Future<void> _operations = Future.value();
  Future<T> _exclusive<T>(Future<T> Function() operation) {
    final result = _operations.then((_) => operation());
    _operations = result.then((_) {}, onError: (_) {});
    return result;
  }

  Future<Map<String, dynamic>> request(
    String scope,
    String path, {
    String method = 'GET',
    Map<String, dynamic> body = const {},
    int protocol = 3,
    Set<String> features = const {},
  }) async {
    await ready;
    final negotiated = <String>{
      if (features.contains('field_delta_v1')) 'field_delta_v1',
      if (path == 'e2ee-fresh/state' && body.containsKey('known'))
        'e2ee_state_known_v1',
      if (path == 'snapshot' && body.containsKey('kinds')) 'snapshot_kinds_v1',
    };
    try {
      return await _exclusive(() {
        if (state.session?.scope != scope || _storageFailed) {
          throw const LiveSyncErrorGlitch('unauthorized');
        }
        return _authorized(
          path,
          method: method,
          body: body,
          protocol: protocol,
          features: features,
        );
      });
    } on LiveSyncErrorGlitch catch (error) {
      if (negotiated.isEmpty ||
          !(const {
                'invalid_request',
                'invalid_e2ee',
                'invalid_page',
              }.contains(error.code) ||
              error.code == 'request_failed' &&
                  const {400, 422}.contains(error.httpStatus))) {
        rethrow;
      }
      await negotiate(refresh: true);
      if (negotiated.any(_capabilities.contains)) rethrow;
      return request(
        scope,
        path,
        method: method,
        protocol: protocol,
        body: {...body}
          ..removeWhere(
            (key, _) =>
                path == 'snapshot' && key == 'kinds' ||
                path == 'e2ee-fresh/state' && key == 'known',
          ),
        features: features.difference(negotiated),
      );
    }
  }

  Future<Map<String, dynamic>> pairingRequest(
    LiveSyncSessionGlitch original,
    String path,
    Map<String, dynamic> body,
  ) => _exclusive(() {
    final session = state.session;
    if (session == null ||
        session.scope != original.scope ||
        session.accessToken != original.accessToken ||
        _storageFailed ||
        !supportsE2eeDevices ||
        path == 'reset' && !supportsE2eeReset ||
        (path.startsWith('reset-') || body.containsKey('reset_proof')) &&
            !supportsE2eeResetPasskey) {
      throw const LiveSyncErrorGlitch('session_changed');
    }
    return _api.request(
      session.server,
      'e2ee-fresh/$path',
      body: body,
      token: session.accessToken,
    );
  });

  Future<LiveSyncSessionGlitch> eventSession(
    String scope, {
    bool refresh = false,
  }) async {
    await ready;
    if (refresh || state.session?.needsRefresh == true) {
      await request(scope, 'account');
    }
    final session = state.session;
    if (session == null || session.scope != scope) {
      throw const LiveSyncErrorGlitch('unauthorized');
    }
    return session;
  }

  LiveSyncStoreGlitch get _store => ref.read(liveSyncStoreProviderGlitch);
  LiveSyncApiGlitch get _api => ref.read(liveSyncApiProviderGlitch);

  @override
  LiveSyncStateGlitch build() {
    ref.onDispose(() => _storageRetry?.cancel());
    ready = Future.microtask(_load);
    return const LiveSyncStateGlitch();
  }

  void _set({
    bool? busy,
    bool? liveSelected,
    LiveSyncSessionGlitch? session,
    bool clearSession = false,
    String? error,
    List<Map<String, dynamic>>? devices,
  }) {
    if (!ref.mounted) return;
    state = LiveSyncStateGlitch(
      loaded: true,
      busy: busy ?? state.busy,
      liveSelected: liveSelected ?? state.liveSelected,
      session: clearSession ? null : session ?? state.session,
      error: error,
      devices: clearSession ? const [] : devices ?? state.devices,
    );
  }

  Future<void> retryStorage() async {
    await ready;
    await _exclusive(() async {
      if (_storageFailed && !state.busy) await _load();
    });
  }

  void _scheduleStorageRetry() {
    _storageRetry?.cancel();
    _storageRetry = null;
    if (!_storageFailed) {
      _storageAttempt = 0;
    } else if (ref.mounted) {
      _storageRetry = Timer(
        Duration(seconds: min(300, 1 << min(_storageAttempt++, 9))),
        () => unawaited(retryStorage()),
      );
    }
  }

  Future<void> _load({bool signIn = false}) async {
    final bool live;
    try {
      live = await _store.readMode();
      _modeFailed = false;
      _set(liveSelected: live);
    } catch (_) {
      _modeFailed = true;
      _set(error: 'settings_unavailable');
      return;
    }
    try {
      final raw = await _store.read();
      if (raw == null) {
        if (live && !signIn) throw const LiveSyncErrorGlitch('secure_storage');
        _storageFailed = false;
        _set();
        return;
      }
      final saved = jsonDecode(raw) as Map<String, dynamic>;
      final session = saved['session'] == null
          ? null
          : LiveSyncSessionGlitch(
              normalizeLiveSyncServerGlitch(saved['server'] as String),
              Map<String, dynamic>.from(saved['session'] as Map),
            );
      _storageFailed = false;
      _set(session: session);
    } catch (_) {
      _storageFailed = true;
      _set(error: 'secure_storage');
    } finally {
      _scheduleStorageRetry();
    }
  }

  Future<void> _save(LiveSyncSessionGlitch? session) async {
    try {
      await _store.write(
        jsonEncode({'server': session?.server, 'session': session?.data}),
      );
      _storageFailed = false;
    } catch (_) {
      _storageFailed = true;
      throw const LiveSyncErrorGlitch('secure_storage');
    }
  }

  Future<void> _run(
    Future<void> Function() operation, {
    bool needsSecrets = true,
    bool signIn = false,
  }) async {
    await ready;
    if (state.busy) return;
    await _exclusive(() async {
      if (state.busy) return;
      _set(busy: true);
      try {
        if (_storageFailed || _modeFailed) await _load(signIn: signIn);
        if (_modeFailed) {
          throw const LiveSyncErrorGlitch('settings_unavailable');
        }
        if (needsSecrets && _storageFailed) {
          throw const LiveSyncErrorGlitch('secure_storage');
        }
        await operation();
        _set(busy: false);
      } on LiveSyncErrorGlitch catch (error) {
        _set(busy: false, error: error.code);
      } catch (_) {
        _set(busy: false, error: 'request_failed');
      }
    });
  }

  Future<void> _checkServer(String server) async {
    if (_checkedServer == server) return;
    final info = await _api.handshake(server);
    _capabilities = (info['capabilities'] as List).whereType<String>().toSet();
    _checkedServer = server;
  }

  Future<void> login(
    String server,
    String email,
    String password,
    String device,
  ) => _run(() async {
    if (state.session != null) {
      throw const LiveSyncErrorGlitch('logout_first');
    }
    server = normalizeLiveSyncServerGlitch(server);
    await _checkServer(server);
    final response = await _api.request(
      server,
      'login',
      protocol: 3,
      body: {
        'email': email.trim(),
        'password': password,
        'device_name': device.trim(),
      },
    );
    await _acceptSession(server, response);
  }, signIn: true);

  Future<void> _acceptSession(
    String server,
    Map<String, dynamic> response,
  ) async {
    final session = LiveSyncSessionGlitch(server, response);
    try {
      await _save(session);
    } catch (_) {
      try {
        await _api.request(server, 'logout', token: session.accessToken);
      } catch (_) {}
      rethrow;
    }
    _set(session: session);
    await _loadDevices();
  }

  static (String, String) _passkeyCodes() {
    final random = Random.secure();
    final verifier = base64UrlEncode(
      List.generate(32, (_) => random.nextInt(256)),
    ).replaceAll('=', '');
    final challenge = base64UrlEncode(
      sha256.convert(ascii.encode(verifier)).bytes,
    ).replaceAll('=', '');
    return (verifier, challenge);
  }

  static (String, Uri) _passkeyDestination(
    String server,
    Map<String, dynamic> started,
  ) {
    final flow = started['flow'];
    final destination = Uri.tryParse(
      started['authorization_url'] as String? ?? '',
    );
    final origin = Uri.parse(server);
    if (flow is! String ||
        !RegExp(r'^[A-Za-z0-9_-]{43}$').hasMatch(flow) ||
        destination == null ||
        !destination.hasAuthority ||
        destination.scheme != origin.scheme ||
        destination.origin != origin.origin ||
        destination.userInfo.isNotEmpty ||
        destination.hasFragment ||
        destination.path != '/passkeys/app' ||
        destination.queryParametersAll.length != 1 ||
        destination.queryParametersAll['flow']?.length != 1 ||
        destination.queryParameters['flow'] != flow) {
      throw const LiveSyncErrorGlitch('invalid_response');
    }
    return (flow, destination);
  }

  Future<void> cancelResetPasskey(
    LiveSyncSessionGlitch session,
    String flow,
  ) async {
    try {
      await pairingRequest(session, 'reset-cancel', {'flow': flow});
    } catch (_) {}
  }

  Future<ResetVerificationGlitch?> verifyResetPasskey(
    LiveSyncSessionGlitch session,
    E2eeSnapshotGlitch snapshot, {
    required Future<bool> Function(Uri) openBrowser,
    required bool Function() active,
  }) async {
    if (!supportsE2eeResetPasskey ||
        isInsecureLiveSyncServerGlitch(session.server)) {
      throw const LiveSyncErrorGlitch('passkey_unavailable');
    }
    bool current() =>
        ref.mounted && identical(state.session, session) && active();
    if (!current()) return null;
    final (verifier, challenge) = _passkeyCodes();
    final start = await pairingRequest(session, 'reset-start', {
      'code_challenge': challenge,
      'generation': snapshot.generation,
      'version': snapshot.version,
    });
    final (flow, destination) = _passkeyDestination(session.server, start);
    var verified = false;
    try {
      if (!current()) return null;
      final ttl = start['expires_in'];
      if (ttl is! int || ttl < 1 || ttl > 300) {
        throw const LiveSyncErrorGlitch('invalid_response');
      }
      final deadline = DateTime.now().add(Duration(seconds: ttl));
      var retry = true;
      if (!await openBrowser(destination)) {
        throw const LiveSyncErrorGlitch('passkey_unavailable');
      }
      while (current()) {
        if (!DateTime.now().isBefore(deadline)) {
          throw const LiveSyncErrorGlitch('passkey_expired');
        }
        final Map<String, dynamic> result;
        try {
          result = await pairingRequest(session, 'reset-exchange', {
            'flow': flow,
            'code_verifier': verifier,
          });
        } on LiveSyncErrorGlitch catch (e) {
          if (!retry || e.code != 'network_error') rethrow;
          retry = false;
          continue;
        }
        if (!current()) return null;
        if (result['pending'] != true) {
          final proof = result['reset_proof'], seconds = result['expires_in'];
          if (proof is! String ||
              !RegExp(r'^[A-Za-z0-9_-]{43}$').hasMatch(proof) ||
              seconds is! int ||
              seconds > 300) {
            throw const LiveSyncErrorGlitch('invalid_response');
          }
          if (seconds <= 0 || !DateTime.now().isBefore(deadline)) {
            throw const LiveSyncErrorGlitch('passkey_expired');
          }
          verified = true;
          return (
            proof: proof,
            flow: flow,
            expires:
                DateTime.now().millisecondsSinceEpoch ~/ 1000 +
                min<int>(270, seconds),
          );
        }
        await Future<void>.delayed(const Duration(seconds: 2));
      }
      return null;
    } finally {
      if (!verified) unawaited(cancelResetPasskey(session, flow));
    }
  }

  bool _passkeyCancelled = false;
  void cancelPasskey() => _passkeyCancelled = true;

  Future<void> loginWithPasskey(
    String server,
    String device, {
    required Future<bool> Function(Uri) openBrowser,
  }) => _run(() async {
    if (state.session != null) {
      throw const LiveSyncErrorGlitch('logout_first');
    }
    final api = _api;
    _passkeyCancelled = false;
    server = normalizeLiveSyncServerGlitch(server);
    final info = await api.handshake(server);
    if (info['capabilities'] is! List ||
        !(info['capabilities'] as List).contains('passkeys')) {
      throw const LiveSyncErrorGlitch('passkey_unavailable');
    }
    _checkedServer = server;
    _capabilities = (info['capabilities'] as List).whereType<String>().toSet();
    final (verifier, challenge) = _passkeyCodes();
    final started = await api.request(
      server,
      'passkeys/start',
      body: {'device_name': device, 'code_challenge': challenge},
    );
    final (flow, destination) = _passkeyDestination(server, started);
    if (_passkeyCancelled || !ref.mounted) return;
    if (!await openBrowser(destination)) {
      throw const LiveSyncErrorGlitch('passkey_unavailable');
    }
    final deadline = DateTime.now().add(const Duration(minutes: 10));
    while (!_passkeyCancelled &&
        ref.mounted &&
        DateTime.now().isBefore(deadline)) {
      final response = await api.request(
        server,
        'passkeys/exchange',
        protocol: 3,
        body: {'flow': flow, 'code_verifier': verifier},
      );
      if (response['pending'] != true) {
        if (_passkeyCancelled || !ref.mounted) {
          final session = LiveSyncSessionGlitch(server, response);
          await api.request(server, 'logout', token: session.accessToken);
          return;
        }
        await _acceptSession(server, response);
        return;
      }
      await Future<void>.delayed(const Duration(seconds: 2));
    }
    if (!_passkeyCancelled && ref.mounted) {
      throw const LiveSyncErrorGlitch('passkey_expired');
    }
  }, signIn: true);

  Future<void> register(
    String server,
    String email,
    String password, {
    String? device,
  }) => _run(() async {
    if (state.session != null) throw const LiveSyncErrorGlitch('logout_first');
    server = normalizeLiveSyncServerGlitch(server);
    await _checkServer(server);
    await _api.request(
      server,
      'register',
      body: {'email': email.trim(), 'password': password},
    );
    if (device != null) {
      final response = await _api.request(
        server,
        'login',
        protocol: 3,
        body: {
          'email': email.trim(),
          'password': password,
          'device_name': device,
        },
      );
      await _acceptSession(server, response);
    }
  }, signIn: true);

  Future<LiveSyncSessionGlitch> _renew(LiveSyncSessionGlitch session) async {
    final refreshed = LiveSyncSessionGlitch(
      session.server,
      await _api.request(
        session.server,
        'refresh',
        body: {'refresh_token': session.refreshToken},
      ),
    );
    if (refreshed.scope != session.scope) {
      throw const LiveSyncErrorGlitch('invalid_response');
    }
    try {
      await _save(refreshed);
    } catch (_) {
      _set(clearSession: true);
      try {
        await _api.request(
          refreshed.server,
          'logout',
          token: refreshed.accessToken,
        );
      } catch (_) {}
      rethrow;
    }
    _set(session: refreshed);
    return refreshed;
  }

  Future<Map<String, dynamic>> _authorized(
    String path, {
    String method = 'GET',
    Map<String, dynamic> body = const {},
    int protocol = 3,
    Set<String> features = const {},
  }) async {
    var session = state.session;
    if (session == null) throw const LiveSyncErrorGlitch('unauthorized');
    var renewed = false;
    try {
      await _checkServer(session.server);
      if (session.needsRefresh) {
        session = await _renew(session);
        renewed = true;
      }
      if (session.data['api_key'] == null &&
          _capabilities.contains('device_keys')) {
        final random = Random.secure();
        final key =
            'ls2_${base64UrlEncode(List.generate(32, (_) => random.nextInt(256))).replaceAll('=', '')}';
        final upgraded = await _api.request(
          session.server,
          'device-key',
          protocol: 3,
          token: session.accessToken,
          body: {'api_key': key},
        );
        if (upgraded['device_id'] != session.deviceId) {
          throw const LiveSyncErrorGlitch('invalid_response');
        }
        session = LiveSyncSessionGlitch(session.server, {
          ...session.data,
          'api_key': key,
        });
        await _save(session);
        _set(session: session);
      }
      try {
        return await _api.request(
          session.server,
          path,
          method: method,
          body: body,
          token: session.accessToken,
          protocol: protocol,
          features: features,
        );
      } on LiveSyncErrorGlitch catch (error) {
        if (renewed || error.code != 'unauthorized') rethrow;
        session = await _renew(session);
        return await _api.request(
          session.server,
          path,
          method: method,
          body: body,
          token: session.accessToken,
          protocol: protocol,
          features: features,
        );
      }
    } on LiveSyncErrorGlitch catch (error) {
      if (error.code == 'unauthorized' || error.code == 'refresh_reused') {
        _set(clearSession: true);
        await _save(null);
      }
      rethrow;
    }
  }

  Future<void> _loadDevices() async {
    final data = await _authorized('devices');
    final devices = data['devices'];
    if (devices is! List ||
        devices.length > 20 ||
        devices.any(
          (device) =>
              device is! Map<String, dynamic> ||
              device['id'] is! String ||
              device['name'] is! String ||
              device['current'] is! bool ||
              device['last_seen'] is! String ||
              DateTime.tryParse(device['last_seen'] as String) == null,
        )) {
      throw const LiveSyncErrorGlitch('invalid_response');
    }
    _set(devices: devices.cast<Map<String, dynamic>>());
    if (_capabilities.contains('device_names')) {
      for (final device in state.devices) {
        if (device['current'] == true &&
            const [
              'android',
              'ios',
              'macos',
              'windows',
              'linux',
            ].contains(device['name'])) {
          final name = await ref.read(liveSyncDeviceNameProviderGlitch.future);
          await _nameThisDevice(name);
        }
      }
    }
  }

  Future<void> _nameThisDevice(String name) async {
    await _authorized('devices/current', method: 'PATCH', body: {'name': name});
    _set(
      devices: [
        for (final item in state.devices)
          {...item, if (item['current'] == true) 'name': name},
      ],
    );
  }

  Future<void> renameAccount(String username, String password) =>
      _run(() async {
        final session = state.session;
        if (session == null) throw const LiveSyncErrorGlitch('unauthorized');
        await _checkServer(session.server);
        if (!_capabilities.contains('login_id')) {
          throw const LiveSyncErrorGlitch('incompatible_server');
        }
        final response = await _authorized(
          'account',
          method: 'PATCH',
          body: {'username': username.trim(), 'password': password},
        );
        final current = state.session!;
        if (response['account_id'] != current.accountId ||
            response['email'] is! String) {
          throw const LiveSyncErrorGlitch('invalid_response');
        }
        final updated = LiveSyncSessionGlitch(current.server, {
          ...current.data,
          'email': response['email'],
        });
        await _save(updated);
        _set(session: updated);
      });

  Future<void> changePassword(String current, String next) => _run(() async {
    final session = state.session;
    if (session == null) throw const LiveSyncErrorGlitch('unauthorized');
    await _checkServer(session.server);
    final response = await _authorized(
      'password',
      method: 'POST',
      body: {'password': current, 'new_password': next},
    );
    if (response['ok'] != true) {
      throw const LiveSyncErrorGlitch('invalid_response');
    }
  });

  Future<void> renameDevice(String value) => _run(() async {
    final name = validateDeviceNameGlitch(value);
    if (state.session != null) {
      await _checkServer(state.session!.server);
      if (!_capabilities.contains('device_names')) {
        throw const LiveSyncErrorGlitch('device_names_unavailable');
      }
      await _nameThisDevice(name);
    }
    await ref.read(liveSyncDeviceNameProviderGlitch.notifier).save(name);
  }, needsSecrets: false);

  Future<void> refreshDevices() => _run(() async {
    if (state.session != null) await _loadDevices();
  });

  Future<void> revokeDevice(String id) => _run(() async {
    final current = state.session?.deviceId == id;
    await _authorized('devices/${Uri.encodeComponent(id)}', method: 'DELETE');
    if (current) {
      await _save(null);
      _set(clearSession: true);
    } else {
      await _loadDevices();
    }
  });

  Future<void> logout() => _run(() async {
    final session = state.session;
    await _save(null);
    _set(clearSession: true);
    if (session != null) {
      try {
        await _api.request(
          session.server,
          'logout',
          token: session.accessToken,
        );
      } catch (_) {
        throw const LiveSyncErrorGlitch('remote_logout_unconfirmed');
      }
    }
  });

  Future<void> selectLive(bool live) => _run(() async {
    if (live && state.session == null) {
      throw const LiveSyncErrorGlitch('unauthorized');
    }
    await _store.writeMode(live);
    _set(liveSelected: live);
  }, needsSecrets: live);
}
