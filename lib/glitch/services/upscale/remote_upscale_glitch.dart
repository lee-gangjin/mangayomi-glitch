import 'package:mangayomi/glitch/services/translate/assistant_client_glitch.dart';
import 'package:mangayomi/glitch/services/wireguard/exit_tunnels_glitch.dart';
import 'package:mangayomi/glitch/services/file_setting_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/e2ee_secrets_glitch.dart';
import 'package:mangayomi/glitch/services/atomic_json_glitch.dart';
import 'package:mangayomi/services/secure_storage.dart';

import 'janai_auto_glitch.dart';

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:mangayomi/glitch/services/upscale/png_black_check_glitch.dart';
import 'package:mangayomi/glitch/services/upscale/upscale_glitch.dart';

const remoteUpscaleDefaultFormatGlitch = 'jpeg';
const remoteUpscaleMaxConcurrencyGlitch = 100;

const remoteUpscaleFormatsGlitch = ['jpeg', 'webp', 'avif', 'png'];
const remoteUpscaleJpegQualityGlitch = 92;
const remoteUpscaleWebpQualityGlitch = 90;
const remoteUpscaleAvifQualityGlitch = 70;

Future<List<String>> remoteUpscaleFormatsForDeviceGlitch() async {
  if (Platform.isWindows || Platform.isLinux) return const ['jpeg', 'png'];
  return await remoteUpscaleAvifSupportedGlitch()
      ? remoteUpscaleFormatsGlitch
      : const ['jpeg', 'webp', 'png'];
}

Future<bool> remoteUpscaleAvifSupportedGlitch([
  DeviceInfoPlugin? deviceInfo,
]) async {
  try {
    final info = deviceInfo ?? DeviceInfoPlugin();
    if (Platform.isAndroid) {
      return (await info.androidInfo).version.sdkInt >= 31;
    }
    if (Platform.isIOS) {
      return _majorVersion((await info.iosInfo).systemVersion) >= 16;
    }
    if (Platform.isMacOS) return (await info.macOsInfo).majorVersion >= 13;
  } catch (_) {}
  return false;
}

int _majorVersion(String version) =>
    int.tryParse(version.split('.').first.trim()) ?? 0;

int remoteUpscaleQualityForGlitch(String format) => switch (format) {
  'webp' => remoteUpscaleWebpQualityGlitch,
  'avif' => remoteUpscaleAvifQualityGlitch,
  _ => remoteUpscaleJpegQualityGlitch,
};

class RemoteUpscaleConfigGlitch {
  const RemoteUpscaleConfigGlitch({
    this.enabled = false,
    this.url = '',
    this.token = '',
    this.format = remoteUpscaleDefaultFormatGlitch,
    this.concurrency = 1,
    this.mode = 0,
  });

  final bool enabled;
  final String url;
  final String token;

  final int mode;

  final int concurrency;

  final String format;

  bool get active => enabled && url.trim().isNotEmpty;

  bool activeFor(int mode) =>
      !MangaUpscaleModeGlitch.fromNative(mode).localOnly &&
      url.trim().isNotEmpty &&
      (enabled || mode == -1);

  int modelFor(int mode) => mode != 0 && this.mode == 0 && mode != -1
      ? mode
      : this.mode == 0
      ? 5
      : this.mode;

  MangaUpscaleModeGlitch modelOr(MangaUpscaleModeGlitch reader) =>
      active && mode != 0 && !reader.localOnly
      ? MangaUpscaleModeGlitch.fromNative(mode)
      : reader;

  RemoteUpscaleConfigGlitch copyWith({
    bool? enabled,
    String? url,
    String? token,
    String? format,
    int? concurrency,
    int? mode,
  }) => RemoteUpscaleConfigGlitch(
    enabled: enabled ?? this.enabled,
    url: url ?? this.url,
    token: token ?? this.token,
    format: format ?? this.format,
    concurrency: (concurrency ?? this.concurrency).clamp(
      1,
      remoteUpscaleMaxConcurrencyGlitch,
    ),
    mode: normalizeJaNaiModeGlitch(mode ?? this.mode),
  );

  Map<String, Object> toJson() => {
    'enabled': enabled,
    'url': url,
    'format': format,
    'concurrency': concurrency,
    'mode': normalizeJaNaiModeGlitch(mode),
  };

  factory RemoteUpscaleConfigGlitch.fromJson(Map<String, dynamic> json) =>
      RemoteUpscaleConfigGlitch(
        enabled: json['enabled'] == true,
        url: (json['url'] as String? ?? '').trim(),
        token: (json['token'] as String? ?? '').trim(),
        format: remoteUpscaleFormatsGlitch.contains(json['format'])
            ? json['format'] as String
            : remoteUpscaleDefaultFormatGlitch,
        concurrency: switch (json['concurrency']) {
          final int n => n.clamp(1, remoteUpscaleMaxConcurrencyGlitch),
          _ => 1,
        },
        mode: switch (json['mode']) {
          final int n when remoteUpscaleModeNameGlitch(n) != null =>
            normalizeJaNaiModeGlitch(n),
          _ => 0,
        },
      );
}

class RemoteUpscaleConfigStoreGlitch {
  RemoteUpscaleConfigStoreGlitch._();

  static const tokenKey = 'glitch_assistant_pair';
  static const _oldTokenKey = 'glitch_assistant_token';
  static Future<File> Function() fileProvider = () async => File(
    '${(await getApplicationSupportDirectory()).path}/glitch_remote_upscale.json',
  );
  static Future<String?> Function() readToken = () => _storedToken();
  static Future<String?> _storedToken() async =>
      await secureStorage.read(key: tokenKey) ??
      await secureStorage.read(key: _oldTokenKey);
  static Future<void> Function(String? value) writeToken = (value) async {
    if (value != null) await secureStorage.write(key: tokenKey, value: value);
    await secureStorage.delete(key: _oldTokenKey);
    if (value == null) await secureStorage.delete(key: tokenKey);
  };
  static Future<RemoteUpscaleConfigGlitch>? _cached;
  static String? _token;

  static RemoteUpscaleConfigGlitch current = const RemoteUpscaleConfigGlitch();

  static Future<RemoteUpscaleConfigGlitch> read() =>
      _cached ??= _read().onError<Object>((error, stack) {
        _cached = null;
        Error.throwWithStackTrace(error, stack);
      });

  static String _pair(RemoteUpscaleConfigGlitch config) =>
      'pair-v1:${jsonEncode([config.url, config.token])}';
  static Future<String> token() async {
    if (_token == null) {
      _cached = null;
      await read();
    }
    return _token!;
  }

  static Future<RemoteUpscaleConfigGlitch> _read() async {
    var config = const RemoteUpscaleConfigGlitch();
    File? file;
    try {
      file = await fileProvider();
      config = RemoteUpscaleConfigGlitch.fromJson(
        jsonDecode(await file.readAsString()) as Map<String, dynamic>,
      );
    } catch (_) {}
    final stored = await readToken();
    if (stored != null && stored.startsWith('pair-v1:')) {
      final [String url, String token] =
          jsonDecode(stored.substring(8)) as List;
      final scrub = config.token.isNotEmpty;
      config = config.copyWith(url: url.trim(), token: token);
      if (scrub) await writeJsonFileGlitch(file!, config.toJson());
    } else if (config.token.isNotEmpty || stored != null && stored.isNotEmpty) {
      final scrub = config.token.isNotEmpty;
      if (!scrub) config = config.copyWith(token: stored);
      try {
        await writeToken(_pair(config));
        if (scrub) await writeJsonFileGlitch(file!, config.toJson());
      } catch (_) {}
    }
    _token = config.token;
    return current = config;
  }

  static Future<void> write(RemoteUpscaleConfigGlitch config) async {
    final file = await fileProvider();
    if (config.token.isNotEmpty) {
      await writeToken(_pair(config));
      _token = config.token;
    } else if (current.token.isNotEmpty) {
      await writeToken(null);
      _token = '';
    }
    try {
      await writeJsonFileGlitch(file, config.toJson());
    } catch (_) {
      reset();
      rethrow;
    }
    current = config;
    _cached = Future.value(config);
    ExitTunnelsGlitch.instance.stopStale();
    unawaited(
      config.url.isEmpty
          ? E2eeSecretsGlitch.forget(e2eeAssistantKeyGlitch)
          : E2eeSecretsGlitch.refresh(),
    );
  }

  static void reset() {
    _cached = null;
    _token = null;
    current = const RemoteUpscaleConfigGlitch();
  }
}

final remoteUpscaleConfigProviderGlitch =
    AsyncNotifierProvider<
      RemoteUpscaleConfigNotifierGlitch,
      RemoteUpscaleConfigGlitch
    >(RemoteUpscaleConfigNotifierGlitch.new);

class RemoteUpscaleConfigNotifierGlitch
    extends AsyncNotifier<RemoteUpscaleConfigGlitch>
    with SerialWritesGlitch<RemoteUpscaleConfigGlitch> {
  @override
  Future<RemoteUpscaleConfigGlitch> build() =>
      RemoteUpscaleConfigStoreGlitch.read();

  Future<void> set(RemoteUpscaleConfigGlitch config) => writeGlitch(() async {
    Future<void> save() => RemoteUpscaleConfigStoreGlitch.write(config);
    if (config.token.isNotEmpty &&
        RemoteUpscaleConfigStoreGlitch.current.token != config.token) {
      await E2eeVaultGlitch.saveLocal(e2eeAssistantKeyGlitch, save);
    } else {
      await save();
    }
    return config;
  });
}

typedef RemoteUpscaleRequestGlitch = (
  String,
  String,
  int,
  int,
  String,
  String,
  String,
  int,
);

const remoteUpscaleMaxBytesGlitch = 32 * 1024 * 1024;

const remoteUpscaleFailedGlitch = -4;

String? remoteUpscaleModeNameGlitch(int mode) => switch (mode) {
  1 => 'waifu2x',
  2 => 'anime4k',
  3 => 'realcugan',
  4 => 'realesrgan',
  5 || 6 => 'janai',
  _ => null,
};

Uri remoteUpscaleEndpointGlitch(String url, String path) {
  final base = url.trim();
  return Uri.parse(base.endsWith('/') ? base : '$base/').resolve(path);
}

final _client = HttpClient()
  ..connectionTimeout = const Duration(seconds: 15)
  ..idleTimeout = const Duration(seconds: 120);

Future<void> _uploadTail = Future.value();

Future<int> remoteUpscaleProcessGlitch(
  RemoteUpscaleRequestGlitch request,
  Future<void> cancelled, {
  Duration timeout = const Duration(minutes: 5),
}) async {
  final previous = _uploadTail;
  final uploaded = Completer<void>();
  _uploadTail = uploaded.future;
  void submitted() {
    if (!uploaded.isCompleted) uploaded.complete();
  }

  var stopped = false;
  unawaited(cancelled.then((_) => stopped = true));
  await previous;
  try {
    if (stopped) return remoteUpscaleFailedGlitch;
    return await _uploadAndUpscale(request, cancelled, timeout, submitted);
  } finally {
    submitted();
  }
}

Future<int> _uploadAndUpscale(
  RemoteUpscaleRequestGlitch request,
  Future<void> cancelled,
  Duration timeout,
  void Function() submitted,
) async {
  final (source, target, _, mode, url, token, format, _) = request;
  final name = remoteUpscaleModeNameGlitch(mode);
  if (name == null) return -3;
  final file = File(source);
  final inputSize = await file.length();
  if (inputSize > remoteUpscaleMaxBytesGlitch) return -2;
  HttpClientRequest? pending;
  StreamSubscription<List<int>>? reading;
  final done = Completer<void>();
  Object? aborted;
  void abort(Object error) {
    aborted = error;
    pending?.abort(error);
    reading?.cancel();
    if (reading != null && !done.isCompleted) done.completeError(error);
  }

  final deadline = Timer(timeout, () => abort(const HttpException('timeout')));
  unawaited(cancelled.then((_) => abort(const HttpException('cancelled'))));
  try {
    final httpRequest = await _client.postUrl(
      remoteUpscaleEndpointGlitch(url, 'v1/upscale').replace(
        queryParameters: {
          'mode': name,
          if (name == 'janai') 'model_revision': janaiRevisionGlitch,
          'scale': '2',
          'format': format,
          'quality': '${remoteUpscaleQualityForGlitch(format)}',
        },
      ),
    );
    pending = httpRequest;
    if (aborted != null) {
      httpRequest.abort(aborted);
      return remoteUpscaleFailedGlitch;
    }
    httpRequest.headers.contentType = ContentType.binary;
    httpRequest.headers.set(HttpHeaders.acceptHeader, 'image/*');
    if (token.isNotEmpty) {
      httpRequest.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
    }
    httpRequest.contentLength = inputSize;
    await httpRequest.addStream(file.openRead(0, inputSize));
    await httpRequest.flush();
    final responseFuture = httpRequest.close();
    submitted();
    final response = await responseFuture;
    final bytes = BytesBuilder(copy: false);
    reading = response.listen(
      (chunk) {
        if (bytes.length + chunk.length > 64 * 1024 * 1024) {
          abort(const HttpException('too_large'));
          return;
        }
        bytes.add(chunk);
      },
      onError: done.completeError,
      onDone: done.complete,
      cancelOnError: true,
    );
    await done.future;
    if (response.statusCode != HttpStatus.ok) {
      return switch (_errorCode(utf8.decode(bytes.takeBytes()))) {
        'unsupported_mode' => -3,
        'too_large' => -2,
        _ => remoteUpscaleFailedGlitch,
      };
    }
    var output = target;
    if (name == 'janai') {
      final model = response.headers.value('x-resolved-model');
      if (response.headers.value('x-model-revision') != janaiRevisionGlitch ||
          model == null ||
          !janaiModelsGlitch.contains(model)) {
        return -3;
      }
      output = janaiOutputPathGlitch(target, model);
    }
    final image = bytes.takeBytes();
    if (image.isEmpty) return remoteUpscaleFailedGlitch;
    if (pngLooksBlackGlitch(image) == true) return remoteUpscaleFailedGlitch;
    final staged = File('$output.part');
    await staged.writeAsBytes(image, flush: true);
    await staged.rename(output);
    return 1;
  } catch (_) {
    return remoteUpscaleFailedGlitch;
  } finally {
    deadline.cancel();
  }
}

String? _errorCode(String body) {
  try {
    final data = jsonDecode(body) as Map<String, dynamic>;
    final error = data['error'];
    return error is Map ? error['code'] as String? : null;
  } catch (_) {
    return null;
  }
}

typedef RemoteUpscaleHealthGlitch = ({
  String version,
  List<String> modes,
  int capacity,
  bool ocr,
});

Future<RemoteUpscaleHealthGlitch> remoteUpscaleHealthGlitch(
  String url,
  String token, {
  Duration timeout = const Duration(seconds: 20),
}) async {
  final data = await assistantHealthGlitch(url, token, timeout: timeout);
  if (data['ok'] != true) throw const HttpException('not ok');
  return (
    version: data['version'] as String? ?? '',
    modes: (data['modes'] as List? ?? const []).cast<String>(),
    ocr: data['ocr'] == true,
    capacity: switch (data['max_concurrency']) {
      final int n when n > 0 => n,
      _ => switch (data['queue']) {
        {'capacity': final int n} when n > 0 => n,
        _ => 0,
      },
    },
  );
}
