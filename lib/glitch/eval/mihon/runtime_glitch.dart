import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:ffi/ffi.dart';
import 'package:path_provider/path_provider.dart';
import 'package:mangayomi/glitch/services/backup_exclusion_glitch.dart';
import 'package:mangayomi/glitch/services/http/cloudflare_headers_glitch.dart';
import 'package:mangayomi/glitch/services/http/sni_fragment_glitch.dart';
import 'package:mangayomi/glitch/services/http/webview_fetch_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/e2ee_cookies_glitch.dart';
import 'package:mangayomi/glitch/services/wireguard/exit_route_glitch.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:mangayomi/services/http/m_client.dart' show cfPort;

import 'failure_glitch.dart';
import 'jellyfin_origin_glitch.dart';
import 'source_glitch.dart';

typedef _Request = Pointer<Utf8> Function(Uint64, Pointer<Utf8>, Pointer<Utf8>);
typedef _Invoke = Pointer<Utf8> Function(int, Pointer<Utf8>, Pointer<Utf8>);

DynamicLibrary _library() {
  if (Platform.isWindows) return DynamicLibrary.open('rust_lib_mangayomi.dll');
  if (Platform.isAndroid || Platform.isLinux) {
    return DynamicLibrary.open('librust_lib_mangayomi.so');
  }
  return DynamicLibrary.process();
}

final _lib = _library();
final _begin = _lib.lookupFunction<Uint64 Function(), int Function()>(
  'glitch_mihon_begin',
);
final _end = _lib.lookupFunction<Void Function(Uint64), void Function(int)>(
  'glitch_mihon_end',
);
final _request = _lib.lookupFunction<_Request, _Invoke>('glitch_mihon_request');
final _sameSite = _lib
    .lookupFunction<
      Bool Function(Pointer<Utf8>, Pointer<Utf8>),
      bool Function(Pointer<Utf8>, Pointer<Utf8>)
    >('glitch_same_site');
final _picture = _lib
    .lookupFunction<
      Pointer<Uint8> Function(Uint64, Pointer<Size>),
      Pointer<Uint8> Function(int, Pointer<Size>)
    >('glitch_mihon_picture');
final _free = _lib
    .lookupFunction<Void Function(Pointer<Utf8>), void Function(Pointer<Utf8>)>(
      'glitch_mihon_free',
    );

bool sameSiteGlitch(String a, String b) {
  final (first, second) = (a.toNativeUtf8(), b.toNativeUtf8());
  try {
    return _sameSite(first, second);
  } finally {
    malloc.free(first);
    malloc.free(second);
  }
}

String mihonRootCertificatesGlitch() {
  final roots = _lib
      .lookupFunction<Pointer<Utf8> Function(), Pointer<Utf8> Function()>(
        'glitch_mihon_roots',
      )();
  if (roots == nullptr) throw StateError('Missing Mihon TLS roots');
  try {
    return roots.toDartString();
  } finally {
    _free(roots);
  }
}

Uint8List? _pictureOf(int token) {
  final size = malloc<Size>();
  try {
    final held = _picture(token, size);
    return held == nullptr
        ? null
        : Uint8List.fromList(held.asTypedList(size.value));
  } finally {
    malloc.free(size);
  }
}

(dynamic, dynamic)? _invoke(
  int token,
  String payload,
  String? apk,
  String? method,
) {
  final request = payload.toNativeUtf8();
  Pointer<Utf8> data = nullptr;
  try {
    for (var i = 0; i < 2; i++) {
      final ptr = _request(token, request, data);
      if (ptr == nullptr) throw StateError('Mihon runtime failed');
      try {
        final response = jsonDecode(ptr.toDartString()) as Map;
        if (response['load'] == true && i == 0) {
          if (apk == null) return null;
          data = apk.toNativeUtf8();
          continue;
        }
        if (response.containsKey('result')) {
          return (response['result'], response['cookies']);
        }
        throw MihonFailureGlitch.fromRuntime(response['error'], method);
      } finally {
        _free(ptr);
      }
    }
    throw StateError('Mihon session expired');
  } finally {
    malloc.free(request);
    if (data != nullptr) malloc.free(data);
  }
}

final _digests = <int?, (int, int, String?, String)>{};

String mihonDigestGlitch(Source source) {
  final apk = source.sourceCode;
  if (apk == null || apk.isEmpty) throw StateError('Missing Mihon APK');
  var digest = _digests[source.id];
  if (digest == null ||
      digest.$1 != apk.length ||
      digest.$2 != apk.hashCode ||
      digest.$3 != source.version) {
    if (apk.length > 22369624) throw const FormatException('APK size limit');
    final bytes = base64Decode(apk);
    if (bytes.length < 4 ||
        bytes[0] != 80 ||
        bytes[1] != 75 ||
        bytes[2] != 3 ||
        bytes[3] != 4) {
      throw const FormatException('Invalid Mihon APK');
    }
    digest = (
      apk.length,
      apk.hashCode,
      source.version,
      sha256.convert(bytes).toString(),
    );
    _digests[source.id] = digest;
  }
  return digest.$4;
}

Duration mihonCallLimitGlitch(Object? method) => Duration(
  seconds: method == 'getChapterList' || method == 'getEpisodeList' ? 120 : 40,
);

Future<(dynamic, dynamic)?> _attempt(
  int token,
  String payload,
  String? apk,
  String? method,
) => Isolate.run(() => _invoke(token, payload, apk, method));

Future<T> mihonLoadedGlitch<T extends Object>(
  Future<T?> Function(String? apk) run,
  String apk,
) async => await run(null) ?? (await run(apk))!;

final _turns = <Object, Future<void>>{};

Future<T> mihonTurnGlitch<T>(
  Object key,
  Duration limit,
  Future<T> Function() run,
) async {
  final before = _turns[key];
  final done = Completer<void>();
  _turns[key] = done.future;
  try {
    await before;
    return await run().timeout(limit);
  } finally {
    if (_turns[key] == done.future) _turns.remove(key);
    done.complete();
  }
}

Future<String>? _support;

Future<String> mihonSupportGlitch(Future<Directory> Function() root) =>
    _support ??=
        () async {
          final path = (await root()).path;
          excludeFromBackupGlitch(
            await Directory('$path/mihon-local').create(recursive: true),
          );
          return path;
        }().catchError((Object error, StackTrace stack) {
          _support = null;
          Error.throwWithStackTrace(error, stack);
        });

class MihonRuntimeGlitch {
  final _tokens = <int>{};
  Future<dynamic> call(
    Source source,
    Map<String, dynamic> body, [
    Future<void>? gone,
  ]) async {
    final digest = mihonDigestGlitch(source);
    final apk = source.sourceCode!;
    final work = body['mangaData'];
    String? stored({required bool favorite}) => work is Map
        ? storedMihonTitleGlitch(
            source,
            work['url'] as String,
            favorite: favorite,
          )
        : null;
    final saved = stored(favorite: true);
    final savedTitle = body['method'] == 'getDetailsManga' ? saved : null;
    final title = saved ?? stored(favorite: false);
    final approval = await jellyfinRequestApprovalGlitch(source, digest, body);
    if (approval == null) await E2eeCookiesGlitch.fresh(source.baseUrl ?? '');
    final settings = settingsRepository.currentOrNull;
    await webviewAgentGlitch.reload();
    final payload = jsonEncode({
      ...body,
      if (title != null) 'mangaData': {...work as Map, 'title': title},
      if (savedTitle != null) 'allowPartialDetails': true,
      'digest': digest,
      'supportDirectory': await mihonSupportGlitch(
        getApplicationSupportDirectory,
      ),
      'directNetwork': ExitRouteGlitch.current == null,
      'managedSni': GlitchSniProxy.managedForRequest,
      'sourceId': mihonIdGlitch(source),
      'lang': source.lang,
      'name': source.name,
      'baseUrl': source.baseUrl,
      'jellyfinApproval': approval,
      if (approval == null) ...{
        if (cfPort > 0) 'webview': [cfPort, webviewFetchKeyGlitch],
        'cookies': [
          for (final entry in settings?.cookiesList ?? const <MCookie>[])
            if (entry.host != null && entry.cookie != null)
              [entry.host, entry.cookie],
        ],
        'userAgent': clearanceUserAgentGlitch(settings?.userAgent),
      },
    });
    final token = _begin();
    _tokens.add(token);
    unawaited(
      gone?.then((_) {
        if (_tokens.remove(token)) _end(token);
      }),
    );
    try {
      final (result, cookies) = await mihonTurnGlitch(
        (digest, mihonIdGlitch(source), source.lang, source.name),
        mihonCallLimitGlitch(body['method']),
        () => _tokens.contains(token)
            ? mihonLoadedGlitch(
                (data) =>
                    _attempt(token, payload, data, body['method'] as String?),
                apk,
              )
            : throw StateError('cancelled'),
      );
      if (cookies is List && cookies.isNotEmpty) {
        await settingsRepository.update(
          (s) => s.cookiesList = mergeMihonCookiesGlitch(
            s.cookiesList ?? const [],
            cookies,
          ),
        );
      }
      if (result is Map && result['body'] == true) {
        result['body'] = _pictureOf(token);
      }
      if (savedTitle != null &&
          result is Map &&
          ((result['title'] as String?)?.trim().isEmpty ?? true)) {
        result['title'] = savedTitle;
      }
      return result;
    } finally {
      if (_tokens.remove(token)) _end(token);
    }
  }

  void dispose() {
    for (final token in _tokens) {
      _end(token);
    }
    _tokens.clear();
  }
}

Future<T> mihonMetadataGlitch<T>(Source source, String method) async {
  final result =
      await MihonRuntimeGlitch().call(source, {'method': method}) as T;
  if (result is List) {
    if (method.startsWith('headers')) {
      if (result.length.isOdd || result.any((value) => value is! String)) {
        throw const FormatException('Invalid Mihon headers');
      }
    } else if (result.any((value) => value is! Map)) {
      throw const FormatException('Invalid Mihon metadata');
    }
  }
  return result;
}

List<MCookie> mergeMihonCookiesGlitch(List<MCookie> stored, List changed) => [
  ...stored.where((old) => !changed.any((entry) => entry[0] == old.host)),
  for (final entry in changed)
    if (entry[1] != '')
      MCookie(
        host: entry[0] as String,
        cookie: _keepClearance(
          entry[1] as String,
          stored.where((old) => old.host == entry[0]).firstOrNull?.cookie,
        ),
      ),
];

String _keepClearance(String next, String? stored) {
  final passed = cookiePairsGlitch(stored)['cf_clearance'];
  if (passed == null) return next;
  return cookieHeaderGlitch({
    ...cookiePairsGlitch(next),
    'cf_clearance': passed,
  });
}
