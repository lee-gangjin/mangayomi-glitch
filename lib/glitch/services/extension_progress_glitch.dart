import 'dart:convert';

import 'package:mangayomi/glitch/services/source_read_context_glitch.dart';

import 'package:mangayomi/eval/interface.dart';
import 'package:mangayomi/eval/javascript/service.dart';

bool glitchSupportsReadProgress(ExtensionService service) =>
    service is JsExtensionService && service.supportsReadProgressGlitch;

Future<bool> glitchSetReadProgress(
  ExtensionService service,
  String url,
  String payload,
) async {
  if (service is! JsExtensionService) return false;
  final message = jsonDecode(payload) as Map<String, dynamic>;
  if (!await sourceReadRequestCurrentGlitch(service.source.id!, url, message)) {
    return false;
  }
  return service.setReadProgressGlitch(
    url,
    Map<String, dynamic>.from(message['progress'] as Map),
  );
}
