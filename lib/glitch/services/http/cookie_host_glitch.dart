import 'package:collection/collection.dart';
import 'package:mangayomi/glitch/services/http/cloudflare_headers_glitch.dart';
import 'package:mangayomi/models/settings.dart';

bool hostsMatchGlitch(String a, String b) {
  a = cookieHostGlitch(a);
  b = cookieHostGlitch(b);
  return a == b || a.endsWith('.$b') || b.endsWith('.$a');
}

String cookieHostGlitch(String key) =>
    key.startsWith('.') || key.startsWith('=') ? key.substring(1) : key;

bool cookieReachesGlitch(String key, String host) {
  final name = cookieHostGlitch(key);
  return name == host || key.startsWith('.') && host.endsWith('.$name');
}

List<MCookie> mergeWebviewCookiesGlitch(
  List<MCookie> stored,
  String host,
  List<(String name, String value, String? domain)> found,
  bool Function(String a, String b) sameSite,
) {
  if (found.isEmpty) return stored;
  final visible = {
    for (final entry in stored)
      if (cookieReachesGlitch(entry.host ?? '', host))
        entry.host!: cookiePairsGlitch(entry.cookie),
  };
  final unused = {
    for (final key in visible.keys.sorted((a, b) {
      final exact = (a.startsWith('=') ? 0 : 1) - (b.startsWith('=') ? 0 : 1);
      return exact == 0 ? b.length.compareTo(a.length) : exact;
    }))
      key: {...visible[key]!},
  };
  final groups = <String, Map<String, String>>{};
  for (final (name, value, domain) in found) {
    var key = groupWebviewCookiesGlitch(host, [
      (name, value, domain),
    ]).keys.single;
    if (key == host) {
      final owners = unused.keys.where((k) => unused[k]!.containsKey(name));
      key =
          owners.firstWhereOrNull((k) => unused[k]![name] == value) ??
          owners.firstOrNull ??
          host;
    } else if (key == '=$host' && visible[host]?[name] == value) {
      key = host;
    }
    unused[key]?.remove(name);
    (groups[key] ??= {})[name] = value;
  }
  final names = {for (final (name, _, _) in found) name};
  final exact = {...?groups['=$host']?.keys};
  final wide = {
    for (final entry in groups.entries)
      if (entry.key.startsWith('.')) ...entry.value.keys,
  };
  groups[host]?.removeWhere(
    (name, _) => exact.contains(name) || wide.contains(name),
  );
  final settled = {
    ...names.where((name) => !exact.contains(name) || wide.contains(name)),
    for (final pairs in visible.values)
      ...pairs.keys.where((name) => !names.contains(name)),
  };
  for (final entry in stored) {
    final key = entry.host ?? '';
    if (visible.containsKey(key)) continue;
    final pairs = cookiePairsGlitch(entry.cookie);
    if (key == cookieHostGlitch(key) && sameSite(key, host)) {
      pairs.removeWhere((name, _) => settled.contains(name));
    }
    groups[key] = pairs;
  }
  return [
    for (final MapEntry(key: key, value: pairs) in groups.entries)
      if (pairs.isNotEmpty)
        MCookie(host: key, cookie: cookieHeaderGlitch(pairs)),
  ];
}

Map<String, String> groupWebviewCookiesGlitch(
  String host,
  Iterable<(String name, String value, String? domain)> cookies,
) {
  final groups = <String, List<String>>{};
  for (final (name, value, domain) in cookies) {
    final scope = (domain ?? '').toLowerCase();
    final key = scope.isEmpty
        ? host
        : scope.startsWith('.')
        ? scope
        : '=$scope';
    groups.putIfAbsent(key, () => []).add('$name=$value');
  }
  return groups.map((key, pairs) => MapEntry(key, pairs.join('; ')));
}
