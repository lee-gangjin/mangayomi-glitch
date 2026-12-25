import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/glitch/services/isolate_service_glitch.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

const String geniexModelIdGlitch = 'qwen3-1.7b-15k-v1-q4_k_m';
const String geniexModelFileGlitch = 'qwen3-1.7b-15k-v1-q4_k_m.gguf';
const String geniexModelUrlGlitch =
    'https://github.com/lee-gangjin/mangayomi-glitch/releases/download/toonviewer-models/$geniexModelFileGlitch';
const int geniexModelSizeGlitch = 1107408864;
const String geniexModelSha256Glitch =
    '18af300ce0e02c88da5df88c7674067bb30a089adc2ac20b7a2e59a4c53f7e63';
const String geniexRuntimeIdGlitch = 'llama_cpp';
const int geniexContextLenGlitch = 2048;
const int geniexMaxNewTokensGlitch = 192;
const double geniexTemperatureGlitch = 0.0;
const List<String> geniexStopTokensGlitch = ['<|im_end|>', '<|endoftext|>'];

const String geniexWebtoonSystemPromptGlitch =
    'You are an expert English-to-Korean webtoon translator. Translate the English line into natural, vivid Korean suited for comic speech bubbles. Keep dialogue concise, preserve tone (casual banmal vs polite jondaetmal), keep ellipses and emotional punctuation natural, and output ONLY the Korean translation.';

const String geniexNovelSystemPromptGlitch =
    'You are an expert English-to-Korean web novel translator. Translate the English passage into natural, immersive Korean literary prose. Use plain declarative past/present endings (~했다/~한다) for narration, natural spoken Korean for quoted dialogue, and follow any provided glossary consistently. Output ONLY the Korean translation.';

const _channel = MethodChannel('glitch/geniex_translate');

bool get geniexTranslatePlatformGlitch => Platform.isAndroid;

Future<File> geniexModelFilePathGlitch() async {
  final dir = await getApplicationSupportDirectory();
  return File(p.join(dir.path, 'models', geniexModelFileGlitch));
}

Future<bool> geniexModelInstalledGlitch() async {
  if (!geniexTranslatePlatformGlitch) return false;
  final file = await geniexModelFilePathGlitch();
  return await file.exists() && await file.length() == geniexModelSizeGlitch;
}

Future<bool> geniexSupportedGlitch() async {
  if (!geniexTranslatePlatformGlitch) return false;
  try {
    return await _channel.invokeMethod<bool>('supported') ?? false;
  } on MissingPluginException {
    return false;
  } catch (e) {
    debugPrint('[GlitchGenieX] supported check failed: $e');
    return false;
  }
}

Future<void> geniexUnloadModelGlitch() async {
  if (!geniexTranslatePlatformGlitch) return;
  try {
    await _channel.invokeMethod<void>('unloadModel');
  } catch (_) {}
}

Future<void> geniexDeleteModelGlitch() async {
  await geniexUnloadModelGlitch();
  final file = await geniexModelFilePathGlitch();
  if (await file.exists()) await file.delete();
  final part = File('${file.path}.part');
  if (await part.exists()) await part.delete();
}

Future<void> geniexDownloadModelGlitch({
  void Function(double? progress, String stage)? onProgress,
}) async {
  final target = await geniexModelFilePathGlitch();
  await target.parent.create(recursive: true);
  final part = File('${target.path}.part');
  final client = HttpClient()..badCertificateCallback = (_, _, _) => false;
  try {
    onProgress?.call(0, 'download');
    var current = Uri.parse(geniexModelUrlGlitch);
    HttpClientResponse? response;
    for (var i = 0; i <= 5; i++) {
      final request = await client
          .getUrl(current)
          .timeout(const Duration(seconds: 30));
      request.followRedirects = false;
      final res = await request.close().timeout(const Duration(seconds: 30));
      if (res.statusCode == 200) {
        response = res;
        break;
      }
      final location = res.headers.value(HttpHeaders.locationHeader);
      if (res.isRedirect && location != null && i < 5) {
        await res.drain<void>();
        current = current.resolve(location);
        if (current.scheme != 'https') {
          throw const HttpException('Insecure redirect blocked');
        }
        continue;
      }
      await res.drain<void>();
      throw HttpException('Download failed (${res.statusCode})');
    }
    if (response == null) throw const HttpException('Too many redirects');

    final sink = part.openWrite();
    var received = 0;
    try {
      await for (final chunk in response.timeout(const Duration(seconds: 60))) {
        sink.add(chunk);
        received += chunk.length;
        onProgress?.call(
          (received / geniexModelSizeGlitch).clamp(0.0, 1.0),
          'download',
        );
      }
      await sink.flush();
    } finally {
      await sink.close();
    }
    if (received != geniexModelSizeGlitch) {
      throw const FormatException('Downloaded size mismatch');
    }
    onProgress?.call(null, 'verify');
    final digest = await sha256.bind(part.openRead()).first;
    if (digest.toString() != geniexModelSha256Glitch) {
      throw const FormatException('SHA-256 verification failed');
    }
    if (await target.exists()) await target.delete();
    await part.rename(target.path);
    onProgress?.call(1.0, 'done');
  } catch (_) {
    if (await part.exists()) await part.delete();
    rethrow;
  } finally {
    client.close(force: true);
  }
}

Future<List<String>> geniexTranslateTextsGlitch(
  List<String> texts, {
  required bool novel,
  String? source,
  String? target,
  GlitchRequestCancellation? cancellation,
}) async {
  if (texts.isEmpty) return const [];
  cancellation?.throwIfCancelled();
  if ((source != null && source.isNotEmpty && source != 'en') ||
      (target != null && target.isNotEmpty && target != 'ko')) {
    throw PlatformException(
      code: 'unsupported_language',
      message: 'Qwen3 1.7B GGUF supports EN->KO only',
    );
  }
  if (!geniexTranslatePlatformGlitch) {
    throw PlatformException(
      code: 'unsupported',
      message: 'GenieX is only available on Android arm64',
    );
  }
  final file = await geniexModelFilePathGlitch();
  if (!await file.exists() || await file.length() != geniexModelSizeGlitch) {
    throw PlatformException(
      code: 'model_missing',
      message: 'Qwen3 1.7B GGUF model is not downloaded',
    );
  }
  await _channel.invokeMethod<bool>('loadModel', {
    'modelPath': file.path,
    'runtimeId': geniexRuntimeIdGlitch,
    'contextLen': geniexContextLenGlitch,
  });
  cancellation?.throwIfCancelled();
  final raw = await _channel.invokeMethod<List<Object?>>('translate', {
    'texts': texts,
    'mode': novel ? 'novel' : 'webtoon',
    'systemPrompt': novel
        ? geniexNovelSystemPromptGlitch
        : geniexWebtoonSystemPromptGlitch,
    'stopTokens': geniexStopTokensGlitch,
    'maxNewTokens': novel ? 384 : geniexMaxNewTokensGlitch,
    'temperature': geniexTemperatureGlitch,
  });
  cancellation?.throwIfCancelled();
  return [
    for (var i = 0; i < texts.length; i++)
      raw != null && i < raw.length ? '${raw[i] ?? ''}' : '',
  ];
}

final geniexModelInstalledProviderGlitch = FutureProvider<bool>(
  (ref) => geniexModelInstalledGlitch(),
);
