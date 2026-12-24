part of '../../../eval/javascript/service.dart';

extension JavascriptServiceGlitch on JsExtensionService {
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
