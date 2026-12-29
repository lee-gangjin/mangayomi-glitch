import 'dart:async';
import 'dart:convert';

import 'package:mangayomi/glitch/services/source_read_context_glitch.dart';

import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/eval/interface.dart';
import 'package:mangayomi/eval/javascript/service.dart';
import 'package:mangayomi/eval/model/m_manga.dart';

bool glitchRunsInWorker(Source? source) {
  switch (source?.sourceCodeLanguage) {
    case SourceCodeLanguage.javascript:
    case SourceCodeLanguage.dart:
    case SourceCodeLanguage.mihon:
    case SourceCodeLanguage.lnreader:
      return true;
    case SourceCodeLanguage.aidoku:
    case null:
      return false;
  }
}

typedef BrowseMetadataGlitch = ({
  List<dynamic> filters,
  bool supportsLatest,
  Map<String, String> headers,
});

BrowseMetadataGlitch glitchBrowseMetadata(ExtensionService service) => (
  filters: service.getFilterList().filters,
  supportsLatest: service.supportsLatest,
  headers: service.getHeaders(),
);

Future<MManga> glitchGetDetail(
  ExtensionService service,
  String url,
  List<String>? known,
) => known != null && service is JsExtensionService
    ? service.getDetailGlitch(url, known)
    : service.getDetail(url);

void glitchResetService(ExtensionService service) {
  if (service is JsExtensionService) service.resetBetweenCallsGlitch();
}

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

enum GlitchRequestPriority { foreground, normal, background }

GlitchRequestPriority glitchRequestPriority(String? method) => switch (method) {
  'getBrowseMetadataGlitch' ||
  'getFiltersGlitch' ||
  'getSupportsLatestGlitch' ||
  'getDetail' ||
  'getPageList' ||
  'getVideoList' ||
  'getHtmlContent' => GlitchRequestPriority.foreground,
  _ => GlitchRequestPriority.normal,
};

class GlitchRequestCancelled implements Exception {
  const GlitchRequestCancelled();
  @override
  String toString() => 'Extension request cancelled';
}

class GlitchRequestCancellation {
  GlitchRequestCancellation({this.interruptRunning = false});
  final bool interruptRunning;
  bool _cancelled = false;
  final _listeners = <void Function()>{};

  void throwIfCancelled() {
    if (_cancelled) throw const GlitchRequestCancelled();
  }

  void Function() listen(void Function() callback) {
    if (_cancelled) {
      callback();
    } else {
      _listeners.add(callback);
    }
    return () => _listeners.remove(callback);
  }

  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    final callbacks = _listeners.toList();
    _listeners.clear();
    for (final callback in callbacks) {
      callback();
    }
  }
}

const glitchBackgroundZoneKey = #glitchBackgroundExtension;

T runBackgroundExtensionGlitch<T>(T Function() body) =>
    runZoned(body, zoneValues: {glitchBackgroundZoneKey: true});

GlitchRequestPriority glitchEffectivePriority(
  GlitchRequestPriority? priority,
  String? serviceType,
) =>
    priority ??
    (Zone.current[glitchBackgroundZoneKey] == true
        ? GlitchRequestPriority.background
        : glitchRequestPriority(serviceType));
