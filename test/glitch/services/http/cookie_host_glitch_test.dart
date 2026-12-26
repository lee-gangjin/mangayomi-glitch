import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/eval/javascript/service.dart';
import 'package:http/http.dart' as http;
import 'package:mangayomi/glitch/eval/mihon/runtime_glitch.dart';
import 'package:mangayomi/glitch/services/http/cloudflare_headers_glitch.dart';
import 'package:mangayomi/glitch/services/http/cookie_host_glitch.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/repositories/db.dart';
import 'package:mangayomi/repositories/db_write_queue.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:mangayomi/services/http/m_client.dart';

Future<String?> _workerAgent((String, int) at) async {
  final (dir, port) = at;
  webviewAgentGlitch.file = () async => File('$dir/agent');
  await Isar.initializeIsarCore(download: true);
  isar = await Isar.open(
    [SourceSchema, SettingsSchema],
    directory: dir,
    name: 'cookie_host',
  );
  try {
    final request = await MCookieManager(null).interceptRequest(
      request: http.Request('GET', Uri.parse('http://127.0.0.1:$port/')),
    );
    return request.headers[HttpHeaders.userAgentHeader];
  } finally {
    await isar.close();
  }
}

void main() {
  test('stored hosts match exactly or on a domain boundary only', () {
    const stored = 'example.com';
    expect(hostsMatchGlitch('example.com', stored), isTrue);
    expect(hostsMatchGlitch('www.example.com', stored), isTrue);
    expect(hostsMatchGlitch('img.cdn.example.com', stored), isTrue);
    expect(hostsMatchGlitch('example.com', 'www.example.com'), isTrue);
    expect(hostsMatchGlitch('notexample.com', stored), isFalse);
    expect(hostsMatchGlitch('example.com.evil.net', stored), isFalse);
    expect(hostsMatchGlitch('example.co', stored), isFalse);
    expect(hostsMatchGlitch('img.example.com', 'www.example.com'), isFalse);
    expect(hostsMatchGlitch('www.example.com', '.example.com'), isTrue);
    expect(hostsMatchGlitch('notexample.com', '.example.com'), isFalse);
    expect(hostsMatchGlitch('www.example.com', '=www.example.com'), isTrue);
    expect(hostsMatchGlitch('example.com.evil.net', '=example.com'), isFalse);
  });

  test('web view cookies keep the reach the browser reported', () {
    expect(
      groupWebviewCookiesGlitch('www.example.com', [
        ('session', 'one', '.Example.com'),
        ('clearance', 'two', '.example.com'),
        ('local', 'three', 'www.example.com'),
        ('legacy', 'four', null),
        ('blank', 'five', ''),
      ]),
      {
        '.example.com': 'session=one; clearance=two',
        '=www.example.com': 'local=three',
        'www.example.com': 'legacy=four; blank=five',
      },
    );
  });

  test('Mihon cookies replace only their own host entry', () {
    final merged = mergeMihonCookiesGlitch(
      [
        MCookie(host: 'example.com', cookie: 'a=1'),
        MCookie(host: 'www.example.com', cookie: 'b=2'),
        MCookie(host: 'other.test', cookie: 'c=3'),
      ],
      [
        ['example.com', 'a=9'],
        ['.example.com', 'w=1'],
      ],
    );
    expect(
      {for (final entry in merged) entry.host: entry.cookie},
      {
        'www.example.com': 'b=2',
        'other.test': 'c=3',
        'example.com': 'a=9',
        '.example.com': 'w=1',
      },
    );
  });

  test('a request that ends late keeps the clearance passed meanwhile', () {
    final merged = mergeMihonCookiesGlitch(
      [MCookie(host: '.example.com', cookie: 'cf_clearance=new; a=1')],
      [
        ['.example.com', 'cf_clearance=old; a=2; b=3'],
      ],
    );
    expect(merged.single.cookie, 'cf_clearance=new; a=2; b=3');
  });

  test('a web view capture replaces older copies and keeps other hosts', () {
    Map<String?, String?> merge(
      Map<String, String> stored,
      List<(String, String, String?)> found,
    ) => {
      for (final entry in mergeWebviewCookiesGlitch(
        [for (final e in stored.entries) MCookie(host: e.key, cookie: e.value)],
        'www.example.com',
        found,
        (a, b) => a.endsWith('example.com') && b.endsWith('example.com'),
      ))
        entry.host: entry.cookie,
    };
    expect(
      merge(
        {
          'www.example.com': 'token=old; pref=1',
          'example.com': 'token=older; other=2',
          '=api.example.com': 'token=api',
          'other.test': 'token=o',
        },
        [
          ('token', 'old', 'www.example.com'),
          ('token', 'new', '.example.com'),
          ('pref', '1', 'www.example.com'),
        ],
      ),
      {
        '.example.com': 'token=new',
        'www.example.com': 'pref=1',
        'example.com': 'other=2',
        '=api.example.com': 'token=api',
        'other.test': 'token=o',
      },
    );
    expect(
      merge(
        {'=www.example.com': 'a=1', '.example.com': 'a=2; login=x'},
        [('a', '3', null), ('a', '2', null)],
      ),
      {'=www.example.com': 'a=3', '.example.com': 'a=2'},
    );
  });

  test('getCookiesPref and removeCookiesForHost use the same rule', () {
    final stored = [
      MCookie()
        ..host = 'example.com'
        ..cookie = 'cf=1',
    ];
    expect(
      MClient.getCookiesPref('https://www.example.com/', cookiesList: stored),
      {'cookie': 'cf=1'},
    );
    expect(
      MClient.getCookiesPref('https://notexample.com/', cookiesList: stored),
      isEmpty,
    );
    expect(
      MClient.getCookiesPref(
        'https://example.com.evil.net/',
        cookiesList: stored,
      ),
      isEmpty,
    );
    expect(MClient.removeCookiesForHost(stored, 'notexample.com'), stored);
    expect(MClient.removeCookiesForHost(stored, 'www.example.com'), isEmpty);
  });

  group('extension Client', () {
    late Directory dir;
    late HttpServer site;
    HttpOverrides? saved;
    setUpAll(() async {
      TestWidgetsFlutterBinding.ensureInitialized();
      saved = HttpOverrides.current;
      HttpOverrides.global = null;
      await Isar.initializeIsarCore(download: true);
      dir = Directory.systemTemp.createTempSync('cookie_host');
      isar = await Isar.open(
        [SourceSchema, SettingsSchema],
        directory: dir.path,
        name: 'cookie_host',
      );
      await settingsRepository.update(
        (s) => s
          ..cookiesList = [
            MCookie()
              ..host = '127.0.0.1'
              ..cookie = 'cf_clearance=stored',
          ]
          ..userAgent = 'stored-ua',
      );
      webviewAgentGlitch.file = () async => File('${dir.path}/agent');
      await keepWebviewAgentGlitch('webview-ua');
      webviewAgentGlitch.current = '';
      site = await HttpServer.bind(InternetAddress.anyIPv4, 0);
      site.listen((req) {
        req.response
          ..write(
            jsonEncode({
              'cookie': req.headers.value('cookie'),
              'ua': req.headers.value('user-agent'),
            }),
          )
          ..close();
      });
    });
    tearDownAll(() async {
      webviewAgentGlitch.current = '';
      await dbWriteQueue.run(() async {});
      await site.close(force: true);
      await isar.close(deleteFromDisk: true);
      dir.deleteSync(recursive: true);
      HttpOverrides.global = saved;
    });

    test(
      'a worker isolate sends a clearance with the web view agent',
      () async {
        expect(
          await compute(_workerAgent, (dir.path, site.port)),
          'webview-ua',
        );
      },
    );

    test('stored cookie and UA go to the stored host only', () async {
      final service = JsExtensionService(
        Source(id: 44, name: 'cookie')
          ..sourceCode =
              '''
        class DefaultExtension extends MProvider {
          async getPopular(page) {
            const c = new Client();
            const same = JSON.parse((await c.get("http://127.0.0.1:${site.port}/", {"User-Agent": "ext-ua"})).body);
            const other = JSON.parse((await c.get("http://localhost:${site.port}/", {"User-Agent": "ext-ua"})).body);
            return {list: [{name: JSON.stringify({same, other})}], hasNextPage: false};
          }
        }
      ''',
      );
      try {
        final popular = await service.getPopular(1);
        expect(jsonDecode(popular.list.single.name!), {
          'same': {'cookie': 'cf_clearance=stored', 'ua': 'webview-ua'},
          'other': {'cookie': null, 'ua': 'ext-ua'},
        });
      } finally {
        service.dispose();
      }
      await Future<void>.delayed(Duration.zero);
    });
  });
}
