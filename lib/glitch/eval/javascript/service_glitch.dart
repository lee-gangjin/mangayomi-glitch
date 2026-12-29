part of '../../../eval/javascript/service.dart';

extension JavascriptServiceGlitch on JsExtensionService {
  bool get supportsReadProgressGlitch {
    _init();
    return runtime
            .evaluate('typeof extention.setReadProgress === "function"')
            .stringResult ==
        'true';
  }

  Future<bool> setReadProgressGlitch(
    String url,
    Map<String, dynamic> progress,
  ) async {
    if (!supportsReadProgressGlitch) return false;
    final result = await runtime.evaluateAsync(
      '(async () => { try { await extention.setReadProgress(${jsonEncode(url)}, ${jsonEncode(progress)}); return true; } catch (_) { return false; } })()',
    );
    _throwIfError(result, 'setReadProgress');
    return result.stringResult == 'true';
  }

  String sourceBaseUrlGlitch() {
    final fallback = source.baseUrl ?? '';
    try {
      final value = _extensionCall<String>('baseUrl', fallback).trim();
      final uri = Uri.tryParse(value);
      if (uri != null &&
          (uri.scheme == 'https' || uri.scheme == 'http') &&
          uri.host.isNotEmpty &&
          uri.userInfo.isEmpty) {
        return value;
      }
    } catch (_) {}
    return fallback;
  }

  Future<MManga> getDetailGlitch(String url, List<String> known) async =>
      MManga.fromJson(
        await _extensionCallAsync(
          'getDetail(${jsonEncode(url)},${jsonEncode({'known': known})})',
        ),
      );

  void resetBetweenCallsGlitch() {
    if (_isInitialized) _jsDomSelector.dispose();
  }
}
