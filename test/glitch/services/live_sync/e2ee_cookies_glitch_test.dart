import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:collection/collection.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/glitch/services/http/cookie_host_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/e2ee_cookies_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/e2ee_devices_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/e2ee_secrets_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/settings_glitch.dart';
import 'package:mangayomi/glitch/services/translate/ai_api_glitch.dart';
import 'package:mangayomi/glitch/services/upscale/remote_upscale_glitch.dart';
import 'package:mangayomi/models/settings.dart';

import 'device_server_glitch.dart';

const _channel = MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
const _site = 'manga.example';
final _sites = [
  'https://www.$_site/',
  for (final name in ['one', 'two', 'three', 'kept', 'new'])
    'https://$name.example/',
  for (var i = 0; i < 200; i++) 'https://site$i.example/',
];

class _Selection extends LiveSyncSettingsControllerGlitch {
  _Selection(this.selected);
  final Set<String> selected;
  @override
  Future<Set<String>> build() async => selected;
  @override
  Future<void> select(String key, bool enabled) async {
    enabled ? selected.add(key) : selected.remove(key);
    state = AsyncData({...selected});
  }
}

bool _sameSite(String a, String b) {
  String site(String host) => host.split('.').reversed.take(2).join('.');
  return site(a) == site(b);
}

class _Device {
  _Device(this.name, this.root, E2eeDeviceGlitch device) {
    container = ProviderContainer(
      overrides: [
        liveSyncSettingsProviderGlitch.overrideWith(() => _Selection(selected)),
      ],
    );
    vault = container.read(
      Provider(
        (ref) => E2eeVaultGlitch(
          device,
          jsonEncode([device.server, device.account, device.device]),
          ref,
          () => true,
        ),
      ),
    );
  }
  final String name;
  final Directory root;
  final secure = <String, String>{};
  final selected = {...liveSyncSettingKeysGlitch};
  final webview = <String, Map<String, (String, int?)>>{};
  final jar = <String, Map<String, String>>{};
  bool android = true;
  late final ProviderContainer container;
  late final E2eeVaultGlitch vault;
  List<MCookie> cookies = [];
  List<String> sources = _sites;

  Future<void> use() async {
    E2eeSecretsGlitch.reset();
    aiApiPresetKeyGlitch(null);
    RemoteUpscaleConfigStoreGlitch.reset();
    RemoteUpscaleConfigStoreGlitch.fileProvider = () async =>
        File('${root.path}/$name-remote.json');
    aiApiSettingGlitch.file = () async => File('${root.path}/$name-ai.json');
    cookieExpiryGlitch.file = () async =>
        File('${root.path}/$name-expiry.json');
    await cookieExpiryGlitch.reload();
    E2eeCookiesGlitch.sameSite = _sameSite;
    E2eeCookiesGlitch.sources = () => sources;
    E2eeCookiesGlitch.read = () => cookies;
    E2eeCookiesGlitch.write = (change) async => cookies = change(cookies);
    E2eeCookiesGlitch.hasWebview = true;
    E2eeCookiesGlitch.webview = (key, remove, add) async {
      webview[key] = add;
      final host = cookieHostGlitch(key);
      jar.forEach((scope, cookies) {
        if (key.startsWith('.')
            ? scope == key
            : scope == '=$host' ||
                  !key.startsWith('=') &&
                      scope.startsWith('.') &&
                      cookieReachesGlitch(scope, host)) {
          cookies.removeWhere((name, _) => remove.contains(name));
        }
      });
      (jar[key.startsWith('.') ? key : '=$host'] ??= {}).addAll({
        for (final e in add.entries) e.key: e.value.$1,
      });
    };
    E2eeCookiesGlitch.webviewCookies = (url) async => [
      for (final (name, value, _) in seen(Uri.parse(url).host)) (name, value),
    ];
    E2eeCookiesGlitch.pull = null;
    E2eeSecretsGlitch.readStore = () async =>
        secure[E2eeSecretsGlitch.storageKey];
    E2eeSecretsGlitch.writeStore = (value) async =>
        secure[E2eeSecretsGlitch.storageKey] = value!;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, (call) async {
          final args = call.arguments as Map;
          if (call.method == 'write') {
            secure[args['key'] as String] = args['value'] as String;
          } else if (call.method == 'delete') {
            secure.remove(args['key']);
          }
          return call.method == 'read' ? secure[args['key']] : null;
        });
    await E2eeSecretsGlitch.load();
    E2eeVaultGlitch.bind(vault.scope);
  }

  void set(String host, String? cookie) {
    cookies = [
      for (final c in cookies)
        if (c.host != host) c,
      if (cookie != null) MCookie(host: host, cookie: cookie),
    ];
  }

  String? cookie(String host) => cookies
      .where((c) => c.host == host)
      .singleOrNull
      ?.cookie
      ?.split('; ')
      .sorted()
      .join('; ');

  List<(String, String, String?)> seen(String host) => [
    for (final MapEntry(key: scope, value: cookies) in jar.entries)
      if (cookieReachesGlitch(scope, host))
        for (final e in cookies.entries)
          (
            e.key,
            e.value,
            scope.startsWith('.')
                ? scope
                : android
                ? null
                : host,
          ),
  ];

  Future<void> browse(String host, [Map<String, String>? login]) async {
    await use();
    await E2eeCookiesGlitch.prepareWebview('https://$host/');
    (jar['=$host'] ??= {}).addAll({'visit': '1', ...?login});
    capture(host);
  }

  void capture(String host) =>
      cookies = mergeWebviewCookiesGlitch(cookies, host, seen(host), _sameSite);

  String get seed =>
      jsonDecode(
            secure[E2eeSecretsGlitch.storageKey]!,
          )['profiles'][vault.scope]['seed']
          as String;

  Future<void> sync() async {
    await use();
    await vault.sync();
  }
}

Future<void> _keepsLogin(
  Future<_Device> Function(String name) login,
  void Function(Duration) advance,
) async {
  final a = await login('phone');
  await a.browse(_site, {'refresh_token': 'r1', 'cf_clearance': 'mine'});
  await a.vault.sync(
    snapshot: await a.vault.device.state(),
    confirmLocal: (_) async => true,
  );
  Future<_Device> join(String name) async {
    final next = await login(name);
    next.selected.remove(extensionCookiesGroupGlitch);
    await a.use();
    final seed = a.seed;
    await next.use();
    await next.vault.sync(
      snapshot: await next.vault.device.state(),
      joining: seed,
      preferServer: true,
      confirmLocal: (_) async => true,
    );
    return next;
  }

  final b = await join('tablet');
  expect(b.cookie(_site), 'refresh_token=r1; visit=1');

  b.jar.clear();
  await b.browse(_site);
  expect(b.cookie(_site), 'refresh_token=r1; visit=1');

  advance(const Duration(seconds: 20));
  a.set(_site, 'refresh_token=r2; visit=1; cf_clearance=mine');
  await a.use();
  expect(await a.vault.stampCookies(), isTrue);
  await a.vault.sync();
  await b.use();
  E2eeCookiesGlitch.pulled = 0;
  E2eeCookiesGlitch.pull = () =>
      b.vault.sync(only: extensionCookiesGroupGlitch);
  await E2eeCookiesGlitch.fresh('https://$_site/list');
  expect(b.cookie(_site), 'refresh_token=r2; visit=1');
  await b.browse(_site);
  expect(b.cookie(_site), 'refresh_token=r2; visit=1');

  advance(const Duration(seconds: 1));
  a.set(_site, 'refresh_token=r3; visit=1; cf_clearance=mine');
  await a.sync();
  expect(E2eeCookiesGlitch.retry, const Duration(seconds: 14));
  advance(const Duration(seconds: 14));
  await a.sync();
  expect(E2eeCookiesGlitch.retry, isNull);
  advance(const Duration(seconds: 1));
  b.set(_site, 'visit=2');
  await b.use();
  expect(await b.vault.stampCookies(), isTrue);
  await b.vault.sync();
  expect(b.cookie(_site), 'refresh_token=r3; visit=1');

  final c = await join('new');
  c.sources = const [];
  expect(c.selected, contains(extensionCookiesGroupGlitch));
  final d = await login('late');
  d.selected.remove(extensionCookiesGroupGlitch);
  d.sources = const [];
  await a.use();
  final seed = a.seed;
  await d.use();
  await d.vault.sync(
    snapshot: await d.vault.device.state(),
    joining: seed,
    preferServer: true,
    confirmLocal: (_) async => true,
  );
  expect(d.cookies, isEmpty);
  d.sources = _sites;
  await d.sync();
  for (final device in [c, d]) {
    expect(device.cookie(_site), 'refresh_token=r3; visit=1');
    await device.browse(_site);
    expect(device.cookie(_site), 'refresh_token=r3; visit=1');
  }

  advance(const Duration(seconds: 1));
  await b.use();
  await E2eeSecretsGlitch.clearCookies(_site, () async => b.set(_site, null));
  await b.vault.sync();
  for (final device in [a, d, b]) {
    await device.sync();
    expect(device.cookie(_site), device == a ? 'cf_clearance=mine' : isNull);
    expect(device.jar['=$_site'], isNot(contains('refresh_token')));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  late DeviceServerGlitch server;
  late _Device a, b;
  var now = 0;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('glitch-cookies-');
    server = DeviceServerGlitch();
    a = _Device('a', root, server.device('a'));
    b = _Device('b', root, server.device('b'));
    now = 1800000000000;
    E2eeCookiesGlitch.now = () => now;
    E2eeCookiesGlitch.cleared.clear();
  });
  tearDown(() {
    E2eeSecretsGlitch.reset();
    a.container.dispose();
    b.container.dispose();
    root.deleteSync(recursive: true);
  });

  Future<void> pair({bool preferServer = true}) async {
    await a.use();
    await a.vault.sync(
      snapshot: await a.vault.device.state(),
      confirmLocal: (_) async => true,
    );
    final seed = a.seed;
    await b.use();
    await b.vault.sync(
      snapshot: await b.vault.device.state(),
      joining: seed,
      preferServer: preferServer,
      confirmLocal: (_) async => true,
    );
  }

  int commits() => server.calls.where((c) => c.contains('"vault"')).length;

  test(
    'a login reaches the other device and nothing readable leaves',
    () async {
      a.set(_site, 'session=login-value; cf_clearance=a-only; _ga=x');
      a.set('anilist.co', 'tracker=1');
      b.set(_site, 'cf_clearance=b-only');
      await pair();
      expect(b.cookie(_site), 'cf_clearance=b-only; session=login-value');
      expect(b.cookie('anilist.co'), isNull);
      expect(b.webview[_site], {'session': ('login-value', null)});
      expect(server.calls.join(), isNot(contains('login-value')));
      expect(server.calls.join(), isNot(contains(_site)));
      expect(server.calls.join(), isNot(contains('cookie')));
      final before = commits();
      await a.sync();
      await b.sync();
      expect(commits(), before);
    },
  );

  test('nothing leaves while E2EE or the item is off, or unapproved', () async {
    a.set(_site, 'session=1');
    await a.sync();
    expect(server.calls, isEmpty);
    a.selected.remove(extensionCookiesGroupGlitch);
    await pair();
    b.set(_site, 'session=1');
    final state = await b.vault.device.state();
    await a.use();
    expect(
      await a.vault.device.read(state, a.seed),
      isNot(contains(e2eeCookiesKeyGlitch)),
    );
    final c = _Device('c', root, server.device('c'))..set(_site, 'session=3');
    addTearDown(c.container.dispose);
    final before = server.calls.length;
    await c.sync();
    expect(server.calls.length, before);
  });

  test('sites merge and the later change of one site wins', () async {
    a.set('one.example', 'session=1');
    b.set('two.example', 'session=2');
    await pair();
    await a.sync();
    expect(a.cookie('two.example'), 'session=2');
    now += 1000;
    a.set('one.example', 'session=1; auth=a');
    await a.use();
    expect(await a.vault.stampCookies(), isTrue);
    now += 1000;
    b.set('one.example', 'session=1; auth=b');
    b.set('three.example', 'session=3');
    await b.sync();
    now += 1000;
    await a.sync();
    await b.sync();
    for (final d in [a, b]) {
      expect(d.cookie('one.example'), 'auth=b; session=1');
      expect(d.cookie('three.example'), 'session=3');
    }
  });

  test(
    'clearing a site does not come back, a lost store is refilled',
    () async {
      a.set(_site, 'session=1');
      a.set('kept.example', 'session=2');
      await pair();
      now += 1000;
      await a.use();
      await E2eeSecretsGlitch.clearCookies(
        _site,
        () async => a.set(_site, null),
      );
      await a.vault.sync();
      await b.sync();
      expect(b.cookie(_site), isNull);
      expect(b.webview[_site], isEmpty);
      await a.sync();
      expect(a.cookie(_site), isNull);
      a.cookies = [];
      await a.sync();
      expect(a.cookie('kept.example'), 'session=2');
      now += 1000;
      a.set('kept.example', 'cf_clearance=x');
      await a.sync();
      await b.sync();
      expect(b.cookie('kept.example'), isNull);
    },
  );

  test('a value that rotates is sent at most once per period', () async {
    a.set(_site, 'view=0');
    await pair();
    final before = commits();
    for (var i = 1; i <= 9; i++) {
      now += 60000;
      a.set(_site, 'view=$i');
      await a.use();
      expect(await a.vault.stampCookies(), isFalse);
      await a.vault.sync();
      await b.sync();
    }
    expect(commits(), before);
    now += 60000;
    await a.sync();
    expect(commits(), before + 1);
    await b.sync();
    expect(b.cookie(_site), 'view=9');
  });

  test('expired cookies are neither sent nor applied nor deletions', () async {
    await a.use();
    a.set(_site, 'short=1; long=2');
    await noteCookieExpiryGlitch(_site, {'short': ('1', now + 1000)});
    await pair();
    expect(b.cookie(_site), 'long=2; short=1');
    now += 5000;
    final c = _Device('c', root, server.device('c'));
    addTearDown(c.container.dispose);
    await a.use();
    final seed = a.seed;
    await c.use();
    await c.vault.sync(
      snapshot: await c.vault.device.state(),
      joining: seed,
      preferServer: true,
    );
    expect(c.cookie(_site), 'long=2');
    final before = commits();
    await a.sync();
    await b.sync();
    expect(commits(), before);
    a.set('new.example', 'short=1');
    await a.use();
    await noteCookieExpiryGlitch('new.example', {'short': ('1', now - 1)});
    await a.vault.sync();
    expect(commits(), before);
  });

  test('cookies kept for one account do not reach another', () async {
    a.set(_site, 'session=1');
    await pair();
    final other = DeviceServerGlitch();
    final next = _Device('a', root, other.device('a', account: 'account-b'))
      ..secure.addAll(a.secure)
      ..cookies = a.cookies;
    addTearDown(next.container.dispose);
    await next.use();
    await next.vault.sync(
      snapshot: await next.vault.device.state(),
      confirmLocal: (_) async => true,
    );
    expect(
      await next.vault.device.read(await next.vault.device.state(), next.seed),
      isNot(contains(e2eeCookiesKeyGlitch)),
    );
  });

  test('many sites stay within the vault and API keys still sync', () async {
    for (var i = 0; i < 200; i++) {
      a.set('site$i.example', 'session=${'x' * 600}');
    }
    await a.use();
    await AiApiKeysGlitch.write('openai', 'sk-test');
    await pair();
    expect(await AiApiKeysGlitch.read('openai'), 'sk-test');
    expect(b.cookies.length, inInclusiveRange(50, 199));
    final before = commits();
    await a.sync();
    await b.sync();
    expect(commits(), before);
    expect(a.cookies, hasLength(200));
  });

  test('a login survives devices, restarts, renewals and reinstalls', () async {
    final devices = <_Device>[];
    addTearDown(() {
      for (final device in devices) {
        device.container.dispose();
      }
    });
    await _keepsLogin((name) async {
      devices.add(_Device(name, root, server.device(name)));
      return devices.last;
    }, (time) => now += time.inMilliseconds);
  });

  test(
    'how far a cookie reaches survives sync, web views and logout',
    () async {
      a.android = false;
      a.jar.addAll({
        '.$_site': {'token': 't1'},
        '=www.$_site': {'session': 's1'},
      });
      a.set('api.$_site', 'legacy=1');
      a.set('=img.$_site', 'auth=i1');
      a.capture('www.$_site');
      await pair();
      Map<String, String> all(_Device device) => {
        for (final c in device.cookies) c.host!: c.cookie!,
      };
      const first = {
        '.$_site': 'token=t1',
        '=www.$_site': 'session=s1',
        'api.$_site': 'legacy=1',
        '=img.$_site': 'auth=i1',
      };
      expect(all(a), first);
      expect(all(b), first);
      await b.use();
      b.jar.clear();
      await E2eeCookiesGlitch.prepareWebview('https://www.$_site/');
      expect(b.jar['.$_site'], {'token': 't1'});
      expect(b.jar['=www.$_site'], {'session': 's1'});
      expect(b.jar['=api.$_site'], {'legacy': '1'});
      b.capture('www.$_site');
      expect(all(b), first);
      b.jar['.$_site']!['token'] = 't2';
      b.jar['=www.$_site']!['session'] = 's2';
      b.capture('www.$_site');
      now += 20000;
      await b.sync();
      await a.sync();
      final renewed = {
        ...first,
        '.$_site': 'token=t2',
        '=www.$_site': 'session=s2',
      };
      expect(all(b), renewed);
      expect(all(a), renewed);
      now += 1000;
      await a.use();
      await E2eeSecretsGlitch.clearCookies(_site, () async => a.cookies = []);
      await a.vault.sync();
      await b.sync();
      await a.sync();
      expect(all(a), isEmpty);
      expect(all(b), isEmpty);
      expect(b.jar.values.expand((cookies) => cookies.keys), isEmpty);
    },
  );

  test(
    'requests share one check and do not wait again after it fails',
    () async {
      await a.use();
      a.set(_site, 'session=1');
      fakeAsync((time) {
        var pulls = 0, done = 0;
        Future<void> Function() result = () => Completer<void>().future;
        E2eeCookiesGlitch.pulled = 0;
        E2eeCookiesGlitch.pull = () {
          pulls++;
          return result();
        };
        void request() => unawaited(
          E2eeCookiesGlitch.fresh('https://$_site/').then((_) => done++),
        );
        void wait(Duration duration) {
          now += duration.inMilliseconds;
          time.elapse(duration);
        }

        for (var i = 0; i < 5; i++) {
          request();
        }
        wait(const Duration(seconds: 2));
        request();
        expect((pulls, done), (1, 0));
        wait(const Duration(seconds: 1));
        expect((pulls, done), (1, 6));
        for (final gap in [Duration.zero, const Duration(minutes: 4)]) {
          wait(gap);
          request();
          time.flushMicrotasks();
        }
        expect((pulls, done), (1, 8));
        wait(const Duration(minutes: 1));
        result = () => Future.error(const SocketException('offline'));
        request();
        time.flushMicrotasks();
        request();
        time.flushMicrotasks();
        expect((pulls, done), (2, 10));
        wait(const Duration(minutes: 5));
        result = () async {};
        request();
        time.flushMicrotasks();
        expect((pulls, done), (3, 11));
      });
    },
  );

  test('only sites of installed extensions sync', () async {
    a.set('.$_site', 'session=1');
    a.set('accounts.other.example', 'SID=1');
    b.sources = ['https://one.example/'];
    b.set('one.example', 'session=2');
    await pair();
    Future<Map<String, dynamic>> sent() async => jsonDecode(
      (await a.vault.device.read(
        await a.vault.device.state(),
        a.seed,
      ))[e2eeCookiesKeyGlitch]!,
    );
    expect((await sent()).keys, unorderedEquals(['.$_site', 'one.example']));
    expect(b.cookie('.$_site'), isNull);
    final before = commits();
    await b.sync();
    a.sources = ['https://one.example/'];
    await a.sync();
    expect(commits(), before);
    expect((await sent())['.$_site'][1], 'session=1');
    b.sources = _sites;
    await b.sync();
    expect(b.cookie('.$_site'), 'session=1');
  });

  test('cookies give way to API keys at the vault limit', () async {
    for (var i = 0; i < 200; i++) {
      a.set('site$i.example', 'session=${'x' * 600}');
    }
    await pair();
    b.selected.remove(extensionCookiesGroupGlitch);
    for (final (device, size) in [(a, 40000), (b, 50000), (a, 65000)]) {
      await device.use();
      await AiApiKeysGlitch.write('openai', 'k' * size);
      await device.vault.sync();
      final state = await device.vault.device.state();
      expect(
        base64Url.decode(base64Url.normalize(state.vault)).length,
        lessThanOrEqualTo(65536),
      );
      final values = await device.vault.device.read(state, device.seed);
      expect(values[e2eeApiKeyGlitch('openai')], 'k' * size);
      expect(
        jsonDecode(values[e2eeCookiesKeyGlitch] ?? '{}'),
        size == 65000 ? isEmpty : isNotEmpty,
      );
      await (device == a ? b : a).sync();
      final before = commits();
      await a.sync();
      await b.sync();
      expect(commits(), before);
    }
    expect(a.cookies, hasLength(200));
  });
}
