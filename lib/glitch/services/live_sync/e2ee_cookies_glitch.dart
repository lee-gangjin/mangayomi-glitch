import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:collection/collection.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:mangayomi/glitch/eval/mihon/runtime_glitch.dart';
import 'package:mangayomi/glitch/repositories/source_site_glitch.dart';
import 'package:mangayomi/glitch/services/file_setting_glitch.dart';
import 'package:mangayomi/glitch/services/http/cloudflare_headers_glitch.dart';
import 'package:mangayomi/glitch/services/http/cookie_host_glitch.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:mangayomi/services/http/m_client.dart'
    show MClient, webViewEnvironment;
import 'package:mangayomi/utils/error_toast.dart';

const e2eeCookiesKeyGlitch = 'client.e2ee.extension_cookies';
const extensionCookiesGroupGlitch = 'extension_cookies';

final _deviceBound = RegExp(
  r'^(cf_clearance|cf_chl.*|_?__cf.*|_cfuvid|__ddg.*|datadome|_abck|ak_bmsc|'
  r'bm_.*|incap_ses_.*|visid_incap_.*|nlbi_.*|reese84|_px.*|aws-waf-token|'
  r'aws.?alb.*|awselb.*|waf_pass)$',
  caseSensitive: false,
);
final _analytics = RegExp(
  r'^(_ga.*|_gid|_gcl_.*|__utm.*|_fbp|_fbc|_ym_.*|_clck|_clsk|_hj.*)$',
  caseSensitive: false,
);

final _login = RegExp(
  r'sess|sid$|auth|token|jwt|login|remember|refresh|access|user|member|account',
  caseSensitive: false,
);
final _antiForgery = RegExp(r'csrf|xsrf', caseSensitive: false);

bool loginCookieGlitch(String name, int? expires, int now) =>
    portableCookieGlitch(name) &&
    !_antiForgery.hasMatch(name) &&
    (_login.hasMatch(name) ||
        expires != null &&
            expires - now >= const Duration(days: 7).inMilliseconds);

bool portableCookieGlitch(String name) =>
    !_deviceBound.hasMatch(name) && !_analytics.hasMatch(name);

String _hash(String text) => text.isEmpty
    ? ''
    : base64Url.encode(sha256.convert(utf8.encode(text)).bytes);

String _portable(String? text) {
  final pairs = cookiePairsGlitch(text)
    ..removeWhere((name, _) => !portableCookieGlitch(name));
  return cookieHeaderGlitch({
    for (final name in pairs.keys.sorted()) name: pairs[name]!,
  });
}

String _names(String text) => cookiePairsGlitch(text).keys.join(';');

final cookieExpiryGlitch = FileSettingGlitch<Map<String, dynamic>>(
  'glitch_cookie_expiry.json',
  const {},
  (text) => {
    for (final e in (jsonDecode(text) as Map<String, dynamic>).entries)
      if (e.value is Map) e.key: e.value,
  },
);

Future<void> noteCookieExpiryGlitch(
  String host,
  Map<String, (String value, int? expires)> cookies,
) async {
  try {
    await cookieExpiryGlitch.load();
    final site = cookieHostGlitch(host);
    final kept = {
      for (final c in E2eeCookiesGlitch.read()) cookieHostGlitch(c.host ?? ''),
      site,
    };
    final next = {
      for (final e in cookieExpiryGlitch.current.entries)
        if (kept.contains(e.key)) e.key: e.value,
      site: {
        ...{...?(cookieExpiryGlitch.current[site] as Map?)}
          ..removeWhere((name, _) => cookies.containsKey(name)),
        for (final MapEntry(key: name, value: (value, expires))
            in cookies.entries)
          if (expires != null && expires > 0) name: [expires, _hash(value)],
      },
    }..removeWhere((_, value) => (value as Map).isEmpty);
    if (jsonEncode(next) != jsonEncode(cookieExpiryGlitch.current)) {
      await cookieExpiryGlitch.save(next);
    }
  } catch (error) {
    recordError(error.runtimeType, source: 'cookie expiry');
  }
}

class CookieMergeGlitch {
  final remote = <String, List<dynamic>>{};
  final known = <String, List<dynamic>>{};
  final apply = <String, List<dynamic>>{};
  bool dirty = false;
  Duration? retry;
}

class E2eeCookiesGlitch {
  E2eeCookiesGlitch._();
  static const rotation = Duration(minutes: 10);
  static const loginRotation = Duration(seconds: 15);
  static const freshFor = Duration(minutes: 1);
  static const freshWait = Duration(seconds: 3);
  static const retryAfter = Duration(minutes: 5);
  static const maxBytes = 48 << 10;
  static const vaultBytes = 65536 - 28;

  static List<MCookie> Function() read = () =>
      settingsRepository.currentOrNull?.cookiesList ?? const [];
  static Future<void> Function(List<MCookie> Function(List<MCookie>)) write =
      (change) => settingsRepository.updateLocalState(
        (s) => s.cookiesList = change(s.cookiesList ?? const []),
      );
  static Future<void> Function(
    String host,
    Set<String> remove,
    Map<String, (String value, int? expires)> add,
  )
  webview = _webview;
  static int Function() now = () => DateTime.now().millisecondsSinceEpoch;
  static final cleared = <String>{};
  static Iterable<String> Function() sources = installedSourceUrlsGlitch;
  static bool Function(String a, String b) sameSite = sameSiteGlitch;

  static (String, Map<String, bool>)? _included;

  static bool Function(String host) scope(String server) {
    final own = Uri.parse(server).host;
    final hosts = {
      for (final url in sources())
        if (Uri.tryParse(url)?.host case final host? when host.isNotEmpty) host,
    };
    final known = hosts.join(' ');
    if (_included?.$1 != known) _included = (known, {});
    final included = _included!.$2;
    return (key) {
      final name = cookieHostGlitch(key);
      return name.isNotEmpty &&
          name != own &&
          !name.endsWith('.$own') &&
          (included[name] ??= hosts.any((host) => sameSite(name, host)));
    };
  }

  static Map<String, String> local(String server) {
    final cookies = read();
    if (cookies.isEmpty) return {};
    final included = scope(server);
    return {
      for (final cookie in cookies)
        if (cookie.host case final host? when included(host))
          host: _portable(cookie.cookie),
    };
  }

  static String? snapshot(String server) {
    final sites = local(server)..removeWhere((_, text) => text.isEmpty);
    return sites.isEmpty ? null : jsonEncode(sites);
  }

  static Map<String, int> _until(String host, String text) {
    final pairs = cookiePairsGlitch(text);
    return {
      for (final site in cookieExpiryGlitch.current.entries)
        if (hostsMatchGlitch(site.key, host))
          for (final e in (site.value as Map).entries)
            if (e.value case [int expires, String hash]
                when pairs[e.key] != null && hash == _hash(pairs[e.key]!))
              e.key as String: expires,
    };
  }

  static Map<String, String> _logins(String text, Map until) => {
    for (final e in cookiePairsGlitch(text).entries)
      if (e.value.isNotEmpty &&
          loginCookieGlitch(e.key, until[e.key] as int?, now()))
        e.key: e.value,
  };

  static List<dynamic> _known(int time, String text, Map until) => text.isEmpty
      ? [time, '']
      : [
          time,
          _hash(text),
          _hash(_names(text)),
          _hash(cookieHeaderGlitch(_logins(text, until))),
        ];

  static (Map<String, List<dynamic>>, bool) stamp(
    Map<String, String> local,
    Map<String, dynamic>? known, {
    bool yields = false,
  }) {
    final time = now();
    final next = <String, List<dynamic>>{};
    var urgent = false;
    for (final e in (known ?? const {}).entries) {
      final previous = e.value as List;
      final text = local[e.key];
      if (text?.isNotEmpty == true || previous[1] == '') {
        next[e.key] = previous;
      } else if (text != null ||
          cleared.any((host) => sameSite(host, cookieHostGlitch(e.key))) ||
          local.keys.any((host) => hostsMatchGlitch(host, e.key))) {
        next[e.key] = [max(time, (previous[0] as int) + 1), ''];
        urgent = true;
      }
    }
    for (final MapEntry(key: host, value: text) in local.entries) {
      final previous = next[host];
      final hash = _hash(text);
      if (text.isEmpty || previous?[1] == hash) continue;
      final base = (previous?[0] as int?) ?? 0;
      final entry = _known(
        previous == null && yields ? 1 : max(time, base + 1),
        text,
        _until(host, text),
      );
      urgent |=
          previous == null ||
          previous.length < 4 ||
          previous[2] != entry[2] ||
          previous[3] != entry[3];
      next[host] = [...entry, previous?.elementAtOrNull(4) ?? base];
    }
    return (next, urgent);
  }

  static Map<String, List<dynamic>>? decode(String? text) {
    if (text == null || text.isEmpty) return {};
    try {
      return {
        for (final e in (jsonDecode(text) as Map<String, dynamic>).entries)
          if (e.value case [int time, String cookie, Map<String, dynamic> until]
              when !cookie.contains(RegExp(r'[\x00-\x1f\x7f]')) &&
                  until.values.every((v) => v is int))
            e.key: [time, cookie, until]
          else
            e.key: throw const FormatException(),
      };
    } on FormatException {
      return null;
    } on TypeError {
      return null;
    }
  }

  static List<dynamic>? _live(List<dynamic> entry) {
    if (entry[1] == '') return entry;
    final time = now();
    final until = entry[2] as Map;
    final pairs = cookiePairsGlitch(entry[1] as String)
      ..removeWhere(
        (name, _) =>
            !portableCookieGlitch(name) ||
            ((until[name] as int?) ?? time + 1) <= time,
      );
    if (pairs.isEmpty) return null;
    return [
      entry[0],
      cookieHeaderGlitch(pairs),
      {
        for (final e in until.entries)
          if (pairs.containsKey(e.key)) e.key: e.value,
      },
    ];
  }

  static List<dynamic>? _entry(String host, String text, List<dynamic> stamp) {
    if (stamp[1] == '') return [stamp[0], '', <String, dynamic>{}];
    return _live([stamp[0], text, _until(host, text)]);
  }

  static CookieMergeGlitch? merge(
    Map<String, String> local,
    Map<String, dynamic>? known,
    String? server, {
    required bool Function(String host) included,
    int limit = maxBytes,
    bool first = false,
    bool? preferServer,
  }) {
    final decoded = decode(server);
    if (decoded == null) return null;
    final before = {for (final e in decoded.entries) e.key: ?_live(e.value)};
    final (stamps, _) = stamp(
      local,
      known,
      yields: preferServer ?? (known == null && !first),
    );
    final result = CookieMergeGlitch();
    final time = now();
    for (final host in {...before.keys, ...stamps.keys}) {
      final stamp = stamps[host];
      final text = local[host] ?? '';
      final theirs = before[host];
      if (!included(host) &&
          (stamp == null ||
              stamp[1] != '' ||
              theirs != null && theirs[0] >= stamp[0])) {
        if (theirs != null) result.remote[host] = theirs;
        if (stamp != null) result.known[host] = stamp;
        continue;
      }
      var mine = stamp == null ? null : _entry(host, text, stamp);
      if (mine == null && theirs == null) {
        if (stamp != null) result.known[host] = stamp;
        continue;
      }
      if (mine != null && theirs != null && mine[1] != theirs[1]) {
        if (preferServer == false && mine[0] <= theirs[0]) {
          mine = [theirs[0] + 1, mine[1], mine[2]];
        }
        final newer = mine[0] == theirs[0]
            ? (mine[1] as String).compareTo(theirs[1] as String) > 0
            : mine[0] > theirs[0];
        final here = _logins(mine[1], mine[2]);
        final there = _logins(theirs[1], theirs[2]);
        final outdated =
            preferServer == null &&
            mine[1] != '' &&
            stamp!.length > 4 &&
            stamp[4] > 0 &&
            stamp[4] < theirs[0] &&
            there.keys.any((name) => !here.containsKey(name));
        final age = time - (theirs[0] as int);
        final login = !const MapEquality().equals(here, there);
        final wait = (login ? loginRotation : rotation).inMilliseconds - age;
        if (newer &&
            !outdated &&
            preferServer == null &&
            age >= 0 &&
            wait > 0 &&
            mine[1] != '' &&
            theirs[1] != '' &&
            _names(mine[1]) == _names(theirs[1])) {
          result.remote[host] = theirs;
          result.known[host] = stamp!;
          if (login && wait < (result.retry?.inMilliseconds ?? wait + 1)) {
            result.retry = Duration(milliseconds: wait);
          }
          continue;
        }
        if (preferServer == true || outdated || !newer) mine = null;
      } else if (mine == null &&
          stamp != null &&
          preferServer != true &&
          stamp[0] > theirs![0]) {
        result.remote[host] = theirs;
        result.known[host] = stamp;
        continue;
      }
      if (mine != null && (theirs == null || mine[1] != theirs[1])) {
        result.remote[host] = mine;
        result.known[host] = [mine[0], ...stamp!.skip(1).take(3)];
        continue;
      }
      result.remote[host] = theirs!;
      if (mine == null && text != theirs[1]) result.apply[host] = theirs;
      result.known[host] = theirs[1] == ''
          ? [theirs[0], '']
          : mine == null
          ? _known(theirs[0], theirs[1], theirs[2])
          : _known(theirs[0], text, _until(host, text));
    }
    _trim(result.remote, limit);
    result.known.removeWhere(
      (host, _) =>
          !result.remote.containsKey(host) && (local[host] ?? '').isEmpty,
    );
    result.dirty = !const DeepCollectionEquality().equals(
      result.remote,
      before,
    );
    return result;
  }

  static int room(Map<String, String> values) => min(
    maxBytes,
    vaultBytes -
        utf8.encode(jsonEncode({...values, e2eeCookiesKeyGlitch: ''})).length,
  );

  static void fit(Map<String, String> values) {
    final text = values[e2eeCookiesKeyGlitch];
    if (text == null || utf8.encode(jsonEncode(values)).length <= vaultBytes) {
      return;
    }
    final sites = decode(text) ?? {};
    _trim(sites, room(values));
    if (sites.isEmpty) {
      values.remove(e2eeCookiesKeyGlitch);
    } else {
      values[e2eeCookiesKeyGlitch] = jsonEncode(sites);
    }
  }

  static void _trim(Map<String, List<dynamic>> sites, int limit) {
    final order = sites.keys.sorted((a, b) {
      final x = sites[a]!, y = sites[b]!;
      if ((x[1] == '') != (y[1] == '')) return x[1] == '' ? -1 : 1;
      final time = (y[0] as int).compareTo(x[0] as int);
      return time == 0 ? a.compareTo(b) : time;
    });
    var used = 0;
    for (final host in order) {
      final size = utf8
          .encode(jsonEncode(jsonEncode({host: sites[host]})))
          .length;
      if (used + size > limit) {
        sites.remove(host);
      } else {
        used += size;
      }
    }
  }

  static Future<Set<String>> store(
    Map<String, List<dynamic>> sites,
    Map<String, String> local,
  ) async {
    final skipped = <String>{};
    final removed = <String, Set<String>>{};
    await write((cookies) {
      final next = [...cookies];
      for (final MapEntry(key: host, value: entry) in sites.entries) {
        final current = next.lastWhereOrNull((c) => c.host == host)?.cookie;
        final text = _portable(current);
        if (text != (local[host] ?? '')) {
          skipped.add(host);
          continue;
        }
        removed[host] = cookiePairsGlitch(text).keys.toSet();
        next.removeWhere((c) => c.host == host);
        final merged = {
          ...cookiePairsGlitch(current)
            ..removeWhere((name, _) => portableCookieGlitch(name)),
          ...cookiePairsGlitch(entry[1] as String),
        };
        if (merged.isNotEmpty) {
          next.add(MCookie(host: host, cookie: cookieHeaderGlitch(merged)));
        }
      }
      return next;
    });
    for (final MapEntry(key: host, value: names) in removed.entries) {
      await _inject(host, {
        ...names,
        ...cookiePairsGlitch(sites[host]![1] as String).keys,
      }, const {});
    }
    for (final host in removed.keys) {
      final entry = sites[host]!;
      final add = {
        for (final e in cookiePairsGlitch(entry[1] as String).entries)
          e.key: (e.value, (entry[2] as Map)[e.key] as int?),
      };
      await noteCookieExpiryGlitch(host, add);
      if (add.isNotEmpty) await _inject(host, const {}, add);
    }
    return skipped;
  }

  static Future<void> Function()? pull;
  static Future<void>? _pulling;
  static int pulled = 0;
  static Duration? retry;

  static Future<void> fresh(String url) async {
    final refresh = pull;
    final time = now();
    if (refresh == null ||
        _pulling == null && time - pulled < freshFor.inMilliseconds) {
      return;
    }
    final host = Uri.tryParse(url)?.host ?? '';
    if (!read().any(
      (c) =>
          hostsMatchGlitch(host, c.host ?? '') &&
          _logins(c.cookie ?? '', _until(c.host!, c.cookie ?? '')).isNotEmpty,
    )) {
      return;
    }
    pulled = time;
    await (_pulling ??= refresh()
        .timeout(freshWait)
        .catchError((Object _) {
          pulled = now() + (retryAfter - freshFor).inMilliseconds;
        })
        .whenComplete(() => _pulling = null));
  }

  static Future<List<(String, String)>> Function(String url) webviewCookies =
      (url) async => [
        for (final c in await CookieManager.instance(
          webViewEnvironment: webViewEnvironment,
        ).getCookies(url: WebUri(url)))
          (c.name, '${c.value}'),
      ];

  static bool hasWebview = !Platform.isLinux;

  static Future<void> prepareWebview(String url) async {
    if (!hasWebview) return;
    Future<void> restore() async {
      await fresh(url);
      await cookieExpiryGlitch.load();
      final host = Uri.parse(url).host;
      for (final entry in read()) {
        final site = entry.host ?? '';
        final name = cookieHostGlitch(site);
        if (name.isEmpty || !sameSite(host, name)) continue;
        final present = await webviewCookies('https://$name/');
        final live = _entry(site, _portable(entry.cookie), const [0, null]);
        if (live == null) continue;
        final add = {
          for (final e in cookiePairsGlitch(live[1] as String).entries)
            if (!present.contains((e.key, e.value)))
              e.key: (e.value, (live[2] as Map)[e.key] as int?),
        };
        if (add.isEmpty) continue;
        await webview(site, {
          for (final (name, _) in present)
            if (add.containsKey(name)) name,
        }, add);
      }
    }

    try {
      await restore().timeout(const Duration(seconds: 5));
    } catch (error) {
      recordError(error.runtimeType, source: 'cookie webview');
    }
  }

  static Future<void> captureWebview(
    String url, [
    InAppWebViewController? controller,
  ]) async {
    try {
      await MClient.setCookie(url, '', controller);
    } catch (error) {
      recordError(error.runtimeType, source: 'cookie webview');
    }
  }

  static Future<void> clearWebview(String host) async {
    for (final entry in read()) {
      if (!sameSite(host, cookieHostGlitch(entry.host ?? ''))) continue;
      await _inject(
        entry.host!,
        cookiePairsGlitch(entry.cookie).keys.toSet(),
        const {},
      );
    }
  }

  static Future<void> _inject(
    String host,
    Set<String> remove,
    Map<String, (String value, int? expires)> add,
  ) async {
    try {
      await webview(host, remove, add);
    } catch (error) {
      recordError(error.runtimeType, source: 'cookie webview');
    }
  }

  static Future<void> _webview(
    String site,
    Set<String> remove,
    Map<String, (String value, int? expires)> add,
  ) async {
    if (Platform.isLinux) return;
    final manager = CookieManager.instance(
      webViewEnvironment: webViewEnvironment,
    );
    final host = cookieHostGlitch(site);
    final url = WebUri('https://$host/');
    final labels = host.split('.');
    final address = labels.length < 2 || InternetAddress.tryParse(host) != null;
    final wide = site.startsWith('.') && !address;
    final apple = Platform.isIOS || Platform.isMacOS;
    final parents = [
      for (var i = 0; i < (address ? 0 : labels.length - 1); i++)
        '.${labels.skip(i).join('.')}',
    ];
    final domains = [
      if (!wide) apple ? host : null,
      if (wide) site else if (!site.startsWith('=')) ...parents,
    ];
    for (final name in remove) {
      for (final domain in domains) {
        await manager.deleteCookie(url: url, name: name, domain: domain);
      }
    }
    for (final MapEntry(key: name, value: (value, expires)) in add.entries) {
      final hostOnly = name.startsWith('__Host-');
      await manager.setCookie(
        url: url,
        name: name,
        value: value,
        domain: wide && !hostOnly ? site : null,
        expiresDate: expires,
        isSecure: hostOnly || name.startsWith('__Secure-') ? true : null,
      );
    }
  }
}
