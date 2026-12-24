import 'dart:convert';
import 'dart:io';

import 'package:shiori/shiori.dart';

import '../../../services/translate/serve_glitch.dart';

import 'package:material_ui/material_ui.dart';
import 'package:mangayomi/glitch/services/translate/assistant_client_glitch.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/glitch/modules/more/settings/assistant_admin_screen_glitch.dart';
import 'package:mangayomi/glitch/services/upscale/remote_upscale_glitch.dart';

class _Config extends RemoteUpscaleConfigNotifierGlitch {
  _Config(this.config);
  RemoteUpscaleConfigGlitch config;
  @override
  Future<RemoteUpscaleConfigGlitch> build() async => config;
  @override
  Future<void> set(RemoteUpscaleConfigGlitch value) async {
    config = value;
    state = AsyncData(value);
  }
}

class _Fake {
  final settings = <String, dynamic>{
    'Listen': ':8787',
    'Concurrency': 1,
    'MaxPixels': 0,
    'OCRConcurrency': 2,
    'TranslateModel': 'gemma4-e4b',
    'LocalApiModel': 'gemma4-e4b',
    'LlmContext': 4096,
    'Log': false,
    'Trace': false,
    'OCRWarm': false,
    'TranslateWarm': true,
    'LocalApi': false,
    'TrayMode': false,
    'OpenaiModel': '',
    'ClaudeModel': '',
    'Wireguard': true,
    'WireguardPort': 45820,
    'WireguardDns': '',
    'WireguardAllowPrivate': false,
    'WireguardSubnet': '10.66.0.0/24',
    'Cast': true,
    'CastListen': '',
    'CastPublicUrl': '',
    'DownloadMaxBytes': 16 << 30,
    'SniFragment': false,
    'SniFragments': 3,
    'SniDelayMs': 2,
    'Doh': false,
    'DohUrl': 'https://cloudflare-dns.com/dns-query',
    'TranslateMangaInstructions': 'manga rule',
    'TranslateNovelInstructions': '',
  };
  final peers = <Map<String, dynamic>>[
    {
      'label': 'phone',
      'address': '10.66.0.2',
      'fingerprint': 'abcdEFGH',
      'created': 1,
      'last_seen': DateTime.now().millisecondsSinceEpoch ~/ 1000,
    },
  ];
  final calls = <List<Object>>[];
  final state = <String, dynamic>{
    'version': '0.9.44',
    'tools': [],
    'install': {'busy': false},
    'update': {},
    'translateModels': [],
    'castDefaultPublicUrl': 'http://100.1.2.3:8788',
    'translationInstructionDefaults': {
      'TranslateMangaInstructions': 'default manga',
      'TranslateNovelInstructions': 'default novel',
    },
  };
  String remoteError = '';
  String? failNext;
  int restartPolls = 0;
  late HttpServer server;

  Map<String, dynamic> get wireguard => failNext == null && remoteError.isEmpty
      ? settings['Wireguard'] == true
            ? {
                'enabled': true,
                'port': settings['WireguardPort'],
                'peers': peers.length,
                'peer_list': peers,
              }
            : {'enabled': false, 'port': settings['WireguardPort']}
      : {
          'enabled': false,
          'port': settings['WireguardPort'],
          'error': remoteError,
        };

  Future<void> start(WidgetTester tester) => tester.runAsync(() async {
    server = await serveGlitch((request) async {
      expect(request.headers.value('authorization'), 'Bearer test');
      final message =
          jsonDecode(await utf8.decoder.bind(request).join()) as Map;
      final path = message['path'] as String;
      var status = 200;
      Map<String, dynamic> reply = {};
      if (path == '/api/state') {
        if (restartPolls > 0) {
          restartPolls--;
          request.response.statusCode = 503;
          await request.response.close();
          return;
        }
        reply = {
          ...state,
          'settings': settings,
          'remote': {'busy': false, 'error': remoteError},
          if (settings.containsKey('Wireguard')) 'wireguard': wireguard,
          if (settings['Cast'] == true)
            'cast': {
              'listen': ':8788',
              'public_url': settings['CastPublicUrl'],
            },
        };
      } else if (path == '/api/translation/cache') {
        reply = {'series': state['cache'] ?? []};
      } else {
        status = 202;
        final body = Map<String, dynamic>.from(message['body'] as Map);
        calls.add([path, body]);
        remoteError = failNext ?? '';
        failNext = null;
        if (path == '/api/settings') settings.addAll(body);
        if (path == '/api/tools/delete') {
          reply = {'restart': true};
          restartPolls = 2;
          if (remoteError.isEmpty) {
            (state['tools'] as List).removeWhere(
              (tool) => tool['name'] == body['name'],
            );
          }
        }
        if (path == '/api/wireguard/peer/delete') {
          peers.removeWhere((peer) => peer['address'] == body['address']);
        }
      }
      request.response.write(
        jsonEncode({'status': status, 'body': jsonEncode(reply)}),
      );
      await request.response.close();
    });
  });

  Future<void> open(WidgetTester tester) async {
    final previous = HttpOverrides.current;
    HttpOverrides.global = null;
    addTearDown(() => HttpOverrides.global = previous);
    addTearDown(assistantClientResetGlitch);
    tester.view.physicalSize = const Size(1200, 5000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await start(tester);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          remoteUpscaleConfigProviderGlitch.overrideWith(
            () => _Config(
              RemoteUpscaleConfigGlitch(
                url: 'http://127.0.0.1:${server.port}',
                token: 'test',
              ),
            ),
          ),
        ],
        child: const MaterialApp(home: AssistantAdminScreenGlitch()),
      ),
    );
    await settle(tester);
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 200; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 100));
      if (find.text('Server token').evaluate().isNotEmpty &&
          find.byType(LinearProgressIndicator).evaluate().isEmpty) {
        return;
      }
    }
    fail('remote settings did not settle');
  }

  Future<void> close(WidgetTester tester) async {
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    for (var i = 0; i < 20; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }
  }
}

String? _subtitle(WidgetTester tester, String key) => tester
    .widget<ShioriSettingRow>(find.byKey(ValueKey('assistant-$key')))
    .subtitle;

void main() {
  testWidgets('model deletion requires confirmation and sends only once', (
    tester,
  ) async {
    final fake = _Fake();
    fake.state['tools'] = [
      {'name': 'test-model', 'installed': true, 'removable': true},
      {'name': 'legacy', 'installed': true},
      {'name': 'selected', 'removable': true, 'removeBlocked': 'In use'},
    ];
    await fake.open(tester);
    final buttons = find.byTooltip('Delete model');
    expect(buttons, findsNWidgets(2));
    expect(
      tester
          .widget<IconButton>(
            find.ancestor(of: buttons.last, matching: find.byType(IconButton)),
          )
          .onPressed,
      isNull,
    );
    expect(find.text('In use'), findsOneWidget);
    await tester.tap(buttons.first);
    await tester.pumpAndSettle();
    expect(find.textContaining('permanently deleted'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(fake.calls, isEmpty);
    await tester.tap(buttons.first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await fake.settle(tester);
    expect(fake.calls, [
      [
        '/api/tools/delete',
        {'name': 'test-model', 'confirm': true},
      ],
    ]);
    await fake.close(tester);
  });

  testWidgets('WireGuard settings save, validate and show status and peers', (
    tester,
  ) async {
    final fake = _Fake();
    await fake.open(tester);
    Future<void> enter(String title, String value, {bool saved = true}) async {
      if (find.byType(TextField).evaluate().isEmpty) {
        await tester.tap(find.text(title));
        await tester.pumpAndSettle();
      }
      final before = fake.calls.length;
      await tester.enterText(find.byType(TextField), value);
      await tester.tap(find.text('Save'));
      if (saved) {
        await tester.pump();
        await fake.settle(tester);
        expect(find.byType(TextField), findsNothing);
      } else {
        await tester.pumpAndSettle();
        expect(find.byType(TextField), findsOneWidget, reason: value);
        expect(fake.calls.length, before, reason: value);
      }
    }

    expect(find.text('WIREGUARD EXIT NODE'), findsOneWidget);
    expect(_subtitle(tester, 'wireguard-status'), 'Running · UDP 45820');
    expect(_subtitle(tester, 'wireguard-peers'), '1');
    expect(_subtitle(tester, 'WireguardDns'), 'System resolver');
    expect(
      tester
          .widget<ShioriSettingRow>(
            find.widgetWithText(ShioriSettingRow, 'phone'),
          )
          .subtitle,
      '10.66.0.2 · abcdEFGH · Seen within 1 hour',
    );

    for (final bad in ['x', '0', '65536']) {
      await enter('UDP port', bad, saved: false);
    }
    await enter('UDP port', '51820');
    expect(fake.calls.last, [
      '/api/settings',
      {'WireguardPort': 51820},
    ]);
    expect(_subtitle(tester, 'wireguard-status'), 'Running · UDP 51820');

    for (final bad in ['dns.example', '9.9.9.9:99999', '9.9.9']) {
      await enter('DNS server', bad, saved: false);
    }
    expect(find.text('Enter an IP address or IP:port.'), findsOneWidget);
    await enter('DNS server', '9.9.9.9:5353');
    expect(fake.calls.last, [
      '/api/settings',
      {'WireguardDns': '9.9.9.9:5353'},
    ]);
    await enter('DNS server', '');
    expect(fake.calls.last, [
      '/api/settings',
      {'WireguardDns': ''},
    ]);

    for (final bad in ['10.0.0.0/8', '10.66.0.0', '10.66.0.0/30', '::/64']) {
      await enter('Tunnel subnet', bad, saved: false);
    }
    expect(find.text('Enter a.b.c.d/16 to /29.'), findsOneWidget);
    await enter('Tunnel subnet', '10.9.0.0/24');
    expect(fake.calls.last, [
      '/api/settings',
      {'WireguardSubnet': '10.9.0.0/24'},
    ]);

    await tester.tap(
      find.widgetWithText(ShioriSwitchRow, 'Allow private destinations'),
    );
    await tester.pump();
    await fake.settle(tester);
    expect(fake.calls.last, [
      '/api/settings',
      {'WireguardAllowPrivate': true},
    ]);

    await tester.tap(find.byTooltip('Remove peer'));
    await tester.pumpAndSettle();
    expect(find.text('phone is removed from the exit node.'), findsOneWidget);
    await tester.tap(find.text('Remove'));
    await tester.pump();
    await fake.settle(tester);
    expect(fake.calls.last, [
      '/api/wireguard/peer/delete',
      {'address': '10.66.0.2'},
    ]);
    expect(find.text('phone'), findsNothing);
    expect(_subtitle(tester, 'wireguard-peers'), '0');

    fake.failNext = 'binding udp port 53: Address already in use';
    await enter('UDP port', '53');
    expect(fake.calls.last, [
      '/api/settings',
      {'WireguardPort': 53},
    ]);
    expect(
      find.text('binding udp port 53: Address already in use'),
      findsOneWidget,
    );
    expect(
      _subtitle(tester, 'wireguard-status'),
      'Error · binding udp port 53: Address already in use',
    );

    await tester.tap(
      find.widgetWithText(ShioriSwitchRow, 'WireGuard exit node'),
    );
    await tester.pump();
    await fake.settle(tester);
    expect(fake.calls.last, [
      '/api/settings',
      {'Wireguard': false},
    ]);
    expect(_subtitle(tester, 'wireguard-status'), 'Off');
    await fake.close(tester);
  });

  testWidgets('cast relay, download limit and instructions save', (
    tester,
  ) async {
    final fake = _Fake();
    await fake.open(tester);
    expect(_subtitle(tester, 'CastListen'), ':8788');
    expect(_subtitle(tester, 'CastPublicUrl'), 'http://100.1.2.3:8788');
    expect(
      _subtitle(tester, 'cast-status'),
      'Running · :8788 · no address the TV reaches',
    );
    expect(_subtitle(tester, 'DownloadMaxBytes'), '16');
    expect(_subtitle(tester, 'TranslateMangaInstructions'), 'manga rule');
    expect(
      _subtitle(tester, 'TranslateNovelInstructions'),
      'No extra instructions',
    );

    await tester.tap(find.text('Address the TV reaches'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'http://tv.example:8788');
    await tester.tap(find.text('Save'));
    await tester.pump();
    await fake.settle(tester);
    expect(fake.calls.last, [
      '/api/settings',
      {'CastPublicUrl': 'http://tv.example:8788'},
    ]);
    expect(
      _subtitle(tester, 'cast-status'),
      'Running · :8788 · http://tv.example:8788',
    );

    await tester.tap(find.text('Result storage limit (GiB)'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      '16',
    );
    await tester.enterText(find.byType(TextField), '0');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsOneWidget);
    await tester.enterText(find.byType(TextField), '20');
    await tester.tap(find.text('Save'));
    await tester.pump();
    await fake.settle(tester);
    expect(fake.calls.last, [
      '/api/settings',
      {'DownloadMaxBytes': 20 << 30},
    ]);
    expect(_subtitle(tester, 'DownloadMaxBytes'), '20');

    await tester.tap(find.text('Novel instructions'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(find.byType(TextField)).maxLines, 8);
    await tester.tap(find.text('Reset to default'));
    await tester.pump();
    await fake.settle(tester);
    expect(fake.calls.last, [
      '/api/settings',
      {'TranslateNovelInstructions': 'default novel'},
    ]);
    expect(_subtitle(tester, 'TranslateNovelInstructions'), 'default novel');

    await tester.tap(find.widgetWithText(ShioriSwitchRow, 'Cast relay'));
    await tester.pump();
    await fake.settle(tester);
    expect(fake.calls.last, [
      '/api/settings',
      {'Cast': false},
    ]);
    expect(_subtitle(tester, 'cast-status'), 'Off');
    await fake.close(tester);
  });

  testWidgets('network settings save and validate', (tester) async {
    final fake = _Fake();
    await fake.open(tester);
    expect(_subtitle(tester, 'SniFragments'), '3');
    expect(_subtitle(tester, 'SniDelayMs'), '2');
    expect(_subtitle(tester, 'DohUrl'), 'https://cloudflare-dns.com/dns-query');

    await tester.tap(find.widgetWithText(ShioriSwitchRow, 'SNI fragmentation'));
    await tester.pump();
    await fake.settle(tester);
    expect(fake.calls.last, [
      '/api/settings',
      {'SniFragment': true},
    ]);

    await tester.tap(find.text('Fragments'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '9');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsOneWidget);
    await tester.enterText(find.byType(TextField), '5');
    await tester.tap(find.text('Save'));
    await tester.pump();
    await fake.settle(tester);
    expect(fake.calls.last, [
      '/api/settings',
      {'SniFragments': 5},
    ]);
    expect(_subtitle(tester, 'SniFragments'), '5');

    await tester.tap(find.widgetWithText(ShioriSwitchRow, 'DNS over HTTPS'));
    await tester.pump();
    await fake.settle(tester);
    expect(fake.calls.last, [
      '/api/settings',
      {'Doh': true},
    ]);

    await tester.tap(find.text('DoH address'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'cloudflare');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsOneWidget);
    await tester.enterText(
      find.byType(TextField),
      'https://dns.google/dns-query',
    );
    await tester.tap(find.text('Save'));
    await tester.pump();
    await fake.settle(tester);
    expect(fake.calls.last, [
      '/api/settings',
      {'DohUrl': 'https://dns.google/dns-query'},
    ]);
    expect(_subtitle(tester, 'DohUrl'), 'https://dns.google/dns-query');
    await fake.close(tester);
  });

  testWidgets(
    'current assistant settings use unified models and validate context',
    (tester) async {
      final previous = HttpOverrides.current;
      HttpOverrides.global = null;
      addTearDown(() => HttpOverrides.global = previous);
      addTearDown(assistantClientResetGlitch);
      tester.view.physicalSize = const Size(1200, 5000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final settings = <String, dynamic>{
        'Listen': ':8787',
        'Concurrency': 1,
        'MaxPixels': 0,
        'OCRConcurrency': 2,
        'TranslateModel': 'gemma4-e4b',
        'TranslateManga': 'gemma4-e4b',
        'TranslateNovel': 'gemma4-e4b',
        'LlmContext': 4096,
        'LocalApiModel': 'gemma4-e4b',
        'LocalApi': false,
        'TranslateWarm': true,
        'TrayMode': false,
      };
      final mutations = <Map<String, dynamic>>[];
      late HttpServer server;
      await tester.runAsync(() async {
        server = await serveGlitch((request) async {
          final requestBody =
              jsonDecode(await utf8.decoder.bind(request).join()) as Map;
          final path = requestBody['path'];
          if (path == '/api/settings') {
            final patch = Map<String, dynamic>.from(requestBody['body'] as Map);
            mutations.add(patch);
            settings.addAll(patch);
          }
          request.response.write(
            jsonEncode({
              'status': path == '/api/settings' ? 202 : 200,
              'body': jsonEncode(
                path == '/api/state'
                    ? {
                        'version': '0.9.40',
                        'settings': settings,
                        'tools': [],
                        'install': {'busy': false},
                        'update': {},
                        'remote': {'busy': false},
                        'translateModels': [
                          {'name': 'gemma4-e4b', 'title': 'Gemma E4B'},
                          {'name': 'gemma4-12b', 'title': 'Gemma 12B'},
                          {
                            'name': 'openai',
                            'title': 'OpenAI API',
                            'cloud': true,
                          },
                          {
                            'name': 'claude',
                            'title': 'Claude API',
                            'cloud': true,
                          },
                        ],
                      }
                    : <String, dynamic>{},
              ),
            }),
          );
          await request.response.close();
        });
      });
      Future<void> finish() async {
        for (var i = 0; i < 60; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
          await tester.pump(const Duration(milliseconds: 100));
          if (find.text('Server token').evaluate().isNotEmpty &&
              find.byType(LinearProgressIndicator).evaluate().isEmpty) {
            return;
          }
        }
        fail('remote settings did not settle');
      }

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            remoteUpscaleConfigProviderGlitch.overrideWith(
              () => _Config(
                RemoteUpscaleConfigGlitch(
                  url: 'http://127.0.0.1:${server.port}',
                  token: 'test',
                ),
              ),
            ),
          ],
          child: const MaterialApp(home: AssistantAdminScreenGlitch()),
        ),
      );
      await finish();
      expect(find.text('Manga model'), findsNothing);
      expect(find.text('Novel model'), findsNothing);
      expect(find.text('Preload last used local model'), findsOneWidget);
      await tester.tap(find.text('Translation model (manga and novel)'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('OpenAI API'));
      await tester.pump();
      await finish();
      expect(mutations.last, {'TranslateModel': 'openai'});

      await tester.tap(find.text('Local API model'));
      await tester.pumpAndSettle();
      expect(find.text('OpenAI API'), findsNothing);
      expect(find.text('Claude API'), findsNothing);
      await tester.tap(find.text('Gemma 12B'));
      await tester.pump();
      await finish();
      expect(mutations.last, {'LocalApiModel': 'gemma4-12b'});

      await tester.tap(find.text('Local model context (tokens)'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        '4096',
      );
      final before = mutations.length;
      for (final value in ['no', '1023', '262145']) {
        await tester.enterText(find.byType(TextField), value);
        await tester.tap(find.text('Save'));
        await tester.pumpAndSettle();
        expect(find.byType(TextField), findsOneWidget);
        expect(mutations.length, before);
      }
      await tester.enterText(find.byType(TextField), '8192');
      await tester.tap(find.text('Save'));
      await tester.pump();
      await finish();
      expect(mutations.last, {'LlmContext': 8192});
      for (final entry in [
        ('Local model OpenAI-compatible API', 'LocalApi', true),
        ('Tray mode (close to tray)', 'TrayMode', true),
        ('Preload last used local model', 'TranslateWarm', false),
      ]) {
        await tester.tap(find.widgetWithText(ShioriSwitchRow, entry.$1));
        await tester.pump();
        await finish();
        expect(mutations.last, {entry.$2: entry.$3});
      }
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      for (var i = 0; i < 20; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump();
      }
    },
  );

  testWidgets(
    'closing remote settings still saves the rotated connection token',
    (tester) async {
      final previous = HttpOverrides.current;
      HttpOverrides.global = null;
      addTearDown(() => HttpOverrides.global = previous);
      tester.view.physicalSize = const Size(1200, 5000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      late HttpServer server;
      var token = 'old-token';
      final mutations = <Map<String, dynamic>>[];
      await tester.runAsync(() async {
        server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        server.listen((request) async {
          expect(request.headers.value('authorization'), 'Bearer $token');
          final body = jsonDecode(
            await utf8.decoder.bind(request).join(),
          ) as Map<String, dynamic>;
          if (body['path'] == '/api/settings') {
            mutations.add(body['body'] as Map<String, dynamic>);
            token = body['body']['Token'] as String;
            request.response.write(jsonEncode({'status': 202, 'body': '{}'}));
          } else {
            request.response.write(
              jsonEncode({
                'status': 200,
                'body': jsonEncode({
                  'version': 'test',
                  'settings': {
                    'Listen': ':8787',
                    'Concurrency': 1,
                    'MaxPixels': 0,
                    'OCRConcurrency': 2,
                    'TranslateManga': 'openai',
                    'TranslateNovel': 'openai',
                    'OpenaiModel': 'model',
                    'ClaudeModel': '',
                  },
                  'TokenConfigured': true,
                  'OpenaiApiKeyConfigured': true,
                  'ClaudeApiKeyConfigured': false,
                  'tools': [],
                  'translateModels': [],
                  'install': {'busy': false},
                  'update': {},
                  'remote': {'busy': false, 'error': ''},
                }),
              }),
            );
          }
          await request.response.close();
        });
      });
      addTearDown(() => server.close(force: true));
      addTearDown(assistantClientResetGlitch);
      final config = _Config(
        RemoteUpscaleConfigGlitch(
          url: 'http://127.0.0.1:${server.port}',
          token: token,
        ),
      );
      final container = ProviderContainer(
        overrides: [
          remoteUpscaleConfigProviderGlitch.overrideWith(() => config),
        ],
      );
      addTearDown(container.dispose);
      await tester.runAsync(() async {
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const MaterialApp(home: AssistantAdminScreenGlitch()),
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 200));
      });
      for (
        var i = 0;
        i < 100 && find.text('Server token').evaluate().isEmpty;
        i++
      ) {
        await tester.pump();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
      }
      expect(find.text('Server token'), findsOneWidget);
      await tester.pumpAndSettle();
      expect(find.text('Remote settings'), findsOneWidget);
      expect(find.text('Manga model'), findsOneWidget);
      expect(find.text('Novel model'), findsOneWidget);
      expect(find.text('Local model context (tokens)'), findsNothing);
      expect(find.text('Translation model (manga and novel)'), findsNothing);
      for (final key in ['TranslateManga', 'TranslateNovel', 'TranslateWarm']) {
        expect(find.byKey(ValueKey('assistant-$key')), findsOneWidget);
      }
      expect(find.text('Preload translation'), findsOneWidget);
      expect(find.text('WIREGUARD EXIT NODE'), findsNothing);
      expect(find.text('old-token'), findsNothing);
      await tester.tap(find.text('Server token'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(find.byType(TextField)).obscureText,
        true,
      );
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        '',
      );
      await tester.enterText(find.byType(TextField), 'new-token');
      await tester.tap(find.text('Save'));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const SizedBox(),
        ),
      );
      for (var i = 0; i < 60 && config.config.token != 'new-token'; i++) {
        await tester.pump(const Duration(milliseconds: 500));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)),
        );
      }
      await tester.pumpAndSettle();
      expect(mutations, [
        {'Token': 'new-token'},
      ]);
      expect(config.config.token, 'new-token');
      expect(find.text('new-token'), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
