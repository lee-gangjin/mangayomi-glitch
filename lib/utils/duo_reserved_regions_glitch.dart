import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:mangayomi/utils/duo_glitch.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

class DuoReservedRegionsGlitch {
  DuoReservedRegionsGlitch._();

  static const channel = MethodChannel('glitch/reserved_regions');
  static final regions = ValueNotifier<List<Rect>>(const []);

  static bool _listening = false;

  static Future<void> refresh() async {
    if (!_listening) {
      _listening = true;
      AppLifecycleListener(onResume: refresh);
      channel.setMethodCallHandler((call) async {
        if (call.method == 'changed') _read(call.arguments as List?);
      });
    }
    try {
      _read(await channel.invokeListMethod<Map>('list'));
    } catch (_) {
      _read(null);
    }
  }

  static void _read(List? list) => _set([
    for (final m in list ?? const [])
      Rect.fromLTRB(
        (m['left'] as num).toDouble(),
        (m['top'] as num).toDouble(),
        (m['right'] as num).toDouble(),
        (m['bottom'] as num).toDouble(),
      ),
  ]);

  static void _set(List<Rect> next) {
    if (!listEquals(regions.value, next)) regions.value = next;
  }
}

Rect? duoStatusClusterGlitch(List<Rect> regions) {
  Rect? cluster;
  for (final r in regions) {
    if (r.top < ShioriLayout.statusBand && r.bottom > 0) {
      cluster = cluster?.expandToInclude(r) ?? r;
    }
  }
  return cluster;
}

Size? _statusSizeGlitch;
Rect? _statusGlitch;

Rect? duoStatusGlitch(Size size) {
  if (size != _statusSizeGlitch) {
    _statusSizeGlitch = size;
    _statusGlitch = null;
  }
  return _statusGlitch =
      duoStatusClusterGlitch(DuoReservedRegionsGlitch.regions.value) ??
      _statusGlitch;
}

double duoStatusRightGlitch(Size size) {
  final status = duoStatusGlitch(size);
  return status == null ? 0 : size.width - status.left;
}

double? duoBarHeightGlitch(Size size) {
  if (!duoExpandedPortraitGlitch(size)) return null;
  final status = duoStatusGlitch(size);
  return status == null ? null : status.bottom + ShioriLayout.bandExtra;
}
