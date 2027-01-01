import 'dart:convert';

const _hostBytesGlitch = "-_.~!\$&'()*+,;=:[]<>\"";

bool _alnumGlitch(int b) =>
    (b >= 48 && b <= 57) || (b >= 65 && b <= 90) || (b >= 97 && b <= 122);

int _hexGlitch(int b) => b >= 48 && b <= 57
    ? b - 48
    : b >= 65 && b <= 70
    ? b - 55
    : b >= 97 && b <= 102
    ? b - 87
    : -1;

List<int>? _unescapeGlitch(String text, bool host) {
  final bytes = utf8.encode(text);
  final result = <int>[];
  for (var i = 0; i < bytes.length;) {
    if (bytes[i] != 37) {
      result.add(bytes[i++]);
      continue;
    }
    if (i + 3 > bytes.length) return null;
    final hi = _hexGlitch(bytes[i + 1]);
    final lo = _hexGlitch(bytes[i + 2]);
    if (hi < 0 || lo < 0) return null;
    final c = hi * 16 + lo;
    if (host && c < 128 && c != 37) return null;
    result.add(c);
    i += 3;
  }
  return result;
}

String _escapedGlitch(List<int> bytes, String allowed) {
  final result = StringBuffer();
  final allowedBytes = allowed.codeUnits;
  for (final b in bytes) {
    if (_alnumGlitch(b) || allowedBytes.contains(b)) {
      result.writeCharCode(b);
    } else {
      result.write('%${b.toRadixString(16).toUpperCase().padLeft(2, '0')}');
    }
  }
  return result.toString();
}

String? _text(List<int>? bytes) {
  if (bytes == null) return null;
  try {
    return utf8.decode(bytes);
  } on FormatException {
    return null;
  }
}

String? serverLiveSyncURLGlitch(String raw) {
  if (raw.isEmpty ||
      utf8.encode(raw).length > 4096 ||
      raw.contains(RegExp(r'[\r\n\x00]'))) {
    return null;
  }
  if (RegExp(r'^[0-9]+$').hasMatch(raw)) return raw;
  final hash = raw.indexOf('#');
  if (hash >= 0) {
    if (_unescapeGlitch(raw.substring(hash + 1), false) == null) return null;
    raw = raw.substring(0, hash);
  }
  if (raw.codeUnits.any((c) => c < 32 || c == 127)) return null;
  var prefix = '';
  var rest = raw;
  if (!raw.startsWith('/') || raw.startsWith('//')) {
    final split = raw.indexOf('://');
    if (split < 0) return null;
    final scheme = raw.substring(0, split).toLowerCase();
    if (scheme != 'http' && scheme != 'https') return null;
    rest = raw.substring(split + 3);
    final slash = rest.indexOf(RegExp('[/?]'));
    final authority = slash < 0 ? rest : rest.substring(0, slash);
    rest = slash < 0 ? '' : rest.substring(slash);
    if (authority.isEmpty ||
        utf8
            .encode(authority)
            .any(
              (b) =>
                  b < 128 &&
                  !_alnumGlitch(b) &&
                  !_hostBytesGlitch.codeUnits.contains(b) &&
                  b != 37,
            )) {
      return null;
    }
    String? host;
    String port;
    if (authority.startsWith('[')) {
      final close = authority.lastIndexOf(']');
      if (close < 0) return null;
      final tail = authority.substring(close + 1);
      if (tail.isNotEmpty && !tail.startsWith(':')) return null;
      port = tail.isEmpty ? '' : tail.substring(1);
      final inner = authority.substring(1, close);
      try {
        Uri.parseIPv6Address(inner.split('%25').first);
      } on FormatException {
        return null;
      }
      host = _text(_unescapeGlitch(inner, true));
      if (host != null) host = '[$host]';
    } else {
      if (authority.contains('[') || authority.contains(']')) return null;
      final colon = authority.indexOf(':');
      port = colon < 0 ? '' : authority.substring(colon + 1);
      host = _text(
        _unescapeGlitch(
          colon < 0 ? authority : authority.substring(0, colon),
          true,
        ),
      );
    }
    if (host == null || host.isEmpty || !RegExp(r'^[0-9]*$').hasMatch(port)) {
      return null;
    }
    if ((scheme == 'http' && port == '80') ||
        (scheme == 'https' && port == '443')) {
      port = '';
    }
    prefix =
        '$scheme://${_escapedGlitch(utf8.encode(host.toLowerCase()), _hostBytesGlitch)}${port.isEmpty ? '' : ':$port'}';
  }
  final mark = rest.indexOf('?');
  var path = mark < 0 ? rest : rest.substring(0, mark);
  final decoded = _unescapeGlitch(path, false);
  if (decoded == null) return null;
  if (!utf8
      .encode(path)
      .every(
        (b) =>
            _alnumGlitch(b) || "-_.~\$&+,:;=@/!()*'[]%".codeUnits.contains(b),
      )) {
    path = _escapedGlitch(decoded, '-_.~\$&+,:;=@/');
  }
  return '$prefix$path${mark < 0 ? '' : rest.substring(mark)}';
}

String? lenientLiveSyncURLGlitch(String raw) {
  final strict = serverLiveSyncURLGlitch(raw);
  if (strict != null) return strict;
  if (raw.isEmpty || utf8.encode(raw).length > 4096) return null;
  final units = raw.codeUnits;
  final fixed = StringBuffer();
  for (var i = 0; i < units.length; i++) {
    final c = units[i];
    final escape =
        i + 2 < units.length &&
        _hexGlitch(units[i + 1]) >= 0 &&
        _hexGlitch(units[i + 2]) >= 0;
    if (c < 32 || c == 127 || (c == 37 && !escape)) {
      fixed.write('%${c.toRadixString(16).toUpperCase().padLeft(2, '0')}');
    } else {
      fixed.writeCharCode(c);
    }
  }
  final text = fixed.toString();
  if (utf8.encode(text).length > 4096) return null;
  return serverLiveSyncURLGlitch(text) ?? text;
}

String? legacyLiveSyncURLGlitch(String value) {
  if (RegExp(r'^[0-9]+$').hasMatch(value) && value.length <= 4096) return value;
  final uri = Uri.tryParse(value);
  if (uri == null ||
      uri.userInfo.isNotEmpty ||
      RegExp(r'%(?![0-9a-fA-F]{2})|[\x00-\x1f]').hasMatch(value) ||
      (uri.hasAuthority &&
          (uri.host.isEmpty || !['http', 'https'].contains(uri.scheme))) ||
      (!uri.hasAuthority &&
          (!value.startsWith('/') || value.startsWith('//')))) {
    return null;
  }
  var suffix = value.split('#').first;
  if (uri.hasAuthority) {
    final authority = RegExp(r'^[a-zA-Z][a-zA-Z0-9+.-]*://[^/?#]*')
        .firstMatch(suffix);
    if (authority == null) return null;
    suffix = suffix.substring(authority.end);
  }
  final query = suffix.indexOf('?');
  final path = query < 0 ? suffix : suffix.substring(0, query);
  final encoded = path.runes
      .map(
        (rune) => rune >= 128 || rune == 32
            ? Uri.encodeComponent(String.fromCharCode(rune))
            : String.fromCharCode(rune),
      )
      .join();
  return '${uri.hasAuthority ? uri.origin : ''}$encoded${query < 0 ? '' : suffix.substring(query)}';
}
