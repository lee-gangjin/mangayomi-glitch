import 'dart:async';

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
