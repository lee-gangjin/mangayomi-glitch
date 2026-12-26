import 'dart:convert';
import 'dart:ffi' show Abi;
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:mangayomi/modules/more/about/providers/check_for_update.dart';
import 'package:mangayomi/utils/log/logger.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:package_info_plus/package_info_plus.dart';

const String glitchReleaseFeedUrl =
    'https://github.com/lee-gangjin/mangayomi-glitch/releases/download/toonviewer-feed/latest.json';

String glitchNormalizeVersion(String version, String buildNumber) {
  final v = version.trim();
  if (v.contains('-glitch.')) return v;
  final build = int.tryParse(buildNumber.trim());
  if (build == null || build < 1000) return v;
  final components = v.split('+').first.split('.');
  if (build >= 12830 && components.length == 3) return v;
  final numbers = v
      .split('+')
      .first
      .split(RegExp(r'[^0-9]+'))
      .where((p) => p.isNotEmpty)
      .take(3)
      .toList();
  while (numbers.length < 3) {
    numbers.add('0');
  }
  final upstream = numbers.join('.');
  const bases = {'0.9.9': 12700, '0.9.10': 12800};
  final explicit = components.length == 4
      ? int.tryParse(components.last)
      : null;
  final base = bases[upstream];
  final rev = explicit ?? (base == null ? 0 : build - base);
  if (rev <= 0) return v;
  return '${numbers.join('.')}-glitch.$rev';
}

@visibleForTesting
(List<int>, int) glitchParseVersion(String version) {
  final v = version.trim().replaceFirst(RegExp(r'^[vV]'), '').split('+').first;
  final parts = v.split('-');
  final numbers = parts.first
      .split('.')
      .map((p) => int.tryParse(p) ?? 0)
      .toList();
  var rev = 0;
  if (parts.length > 1) {
    final m = RegExp(r'^glitch\.(\d+)$').firstMatch(parts[1]);
    if (m != null) rev = int.parse(m.group(1)!);
  }
  return (numbers, rev);
}

int glitchCompareVersions(String a, String b) {
  final (na, ra) = glitchParseVersion(a);
  final (nb, rb) = glitchParseVersion(b);
  final n = na.length > nb.length ? na.length : nb.length;
  for (var i = 0; i < n; i++) {
    final x = i < na.length ? na[i] : 0;
    final y = i < nb.length ? nb[i] : 0;
    if (x != y) return x.compareTo(y);
  }
  return ra.compareTo(rb);
}

@visibleForTesting
const glitchAndroidAbis = ['arm64-v8a', 'armeabi-v7a', 'x86_64', 'x86'];

String glitchCurrentAndroidAbi() => switch (Abi.current()) {
  Abi.androidArm64 => 'arm64-v8a',
  Abi.androidArm => 'armeabi-v7a',
  Abi.androidX64 => 'x86_64',
  Abi.androidIA32 => 'x86',
  _ => '',
};

bool glitchAssetFitsPlatform(
  String url, {
  bool? android,
  bool? ios,
  bool? macos,
  bool? windows,
  bool? linux,
  String? abi,
}) {
  final u = url.toLowerCase();
  final isAndroid = android ?? (!kIsWeb && Platform.isAndroid);
  final isIos = ios ?? (!kIsWeb && Platform.isIOS);
  final isMac = macos ?? (!kIsWeb && Platform.isMacOS);
  final isWin = windows ?? (!kIsWeb && Platform.isWindows);
  final isLinux = linux ?? (!kIsWeb && Platform.isLinux);
  if (isAndroid) {
    if (!u.endsWith('.apk') || (!isTv && u.contains('android-tv'))) {
      return false;
    }
    final tagged = glitchAndroidAbis.where((a) => u.contains('-$a.apk'));
    if (tagged.isEmpty) return true;
    final current = abi ?? glitchCurrentAndroidAbi();
    return current.isNotEmpty && tagged.contains(current);
  }
  if (isIos) {
    return u.endsWith('.ipa');
  }
  if (isMac) {
    return u.endsWith('.dmg') || u.endsWith('.pkg') || u.contains('-macos');
  }
  if (isWin) {
    return u.endsWith('.exe') || u.endsWith('.msix') || u.contains('-windows');
  }
  if (isLinux) {
    return u.endsWith('.appimage') ||
        u.endsWith('.deb') ||
        u.endsWith('.rpm') ||
        u.contains('-linux');
  }
  return false;
}

@visibleForTesting
Future<UpdateInfo?> glitchUpdateFromFeed(
  http.Client client,
  String currentVersion, {
  bool Function(String url)? assetFits,
}) async {
  try {
    final res = await client
        .get(Uri.parse(glitchReleaseFeedUrl))
        .timeout(const Duration(seconds: 15));
    if (res.statusCode != 200) {
      AppLogger.log(
        'Update check: feed returned ${res.statusCode}',
        logLevel: LogLevel.warning,
      );
      return null;
    }
    final json = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
    final version = (json['version'] as String?)?.trim() ?? '';
    if (version.isEmpty) return null;
    if (glitchCompareVersions(currentVersion, version) >= 0) return null;
    final assets = ((json['assets'] as List?) ?? const [])
        .whereType<String>()
        .where(assetFits ?? glitchAssetFitsPlatform)
        .toList();
    if (assets.isEmpty) return null;
    final sizes = {
      for (final package in ((json['packages'] as Map?) ?? const {}).values)
        if (package is Map)
          '${package['url']}': (package['size'] as num?)?.toInt() ?? 0,
    };
    return UpdateInfo(
      version: version,
      notes: (json['notes'] as String?) ?? '',
      pageUrl: (json['htmlUrl'] as String?) ?? '',
      assets: [
        for (final url in assets) UpdateAsset(url, size: sizes[url] ?? 0),
      ],
      publishedAt: DateTime.tryParse((json['publishedAt'] as String?) ?? '')
          ?.toLocal(),
    );
  } catch (e) {
    AppLogger.log('Update check failed: $e', logLevel: LogLevel.warning);
    return null;
  }
}

Future<UpdateInfo?> glitchGetUpdateIfAvailable() async {
  final info = await PackageInfo.fromPlatform();
  final client = http.Client();
  try {
    return await glitchUpdateFromFeed(
      client,
      glitchNormalizeVersion(info.version, info.buildNumber),
    );
  } finally {
    client.close();
  }
}
