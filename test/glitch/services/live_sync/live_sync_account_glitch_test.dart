import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:mangayomi/modules/more/settings/live_sync_qr_glitch.dart';
import 'package:mangayomi/utils/platform_utils.dart';

import 'package:material_ui/material_ui.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/modules/more/settings/live_sync_glitch.dart';
import 'package:mangayomi/modules/more/settings/live_sync_works_glitch.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mangayomi/services/live_sync/account_glitch.dart';
import 'package:mangayomi/services/live_sync/device_name_glitch.dart';
import 'package:mangayomi/services/live_sync/e2ee_devices_glitch.dart';

class _DeviceNameForTest extends LiveSyncDeviceNameGlitch {
  @override
  Future<String> build() async => 'Test model';
}

void main() {
  testWidgets(
    'snapshot timeout aborts the transfer after its longer deadline',
    (tester) async {
      final client = _StalledClientGlitch();
      final api = LiveSyncApiGlitch(client);
      Object? error;
      api
          .request('https://sync.example', 'snapshot')
          .then(
            (_) {},
            onError: (Object e) {
              error = e;
            },
          );
      await tester.pump();
      await tester.pump(const Duration(seconds: 21));
      expect(error, isNull);
      await tester.pump(const Duration(seconds: 40));
      await tester.pump();
      expect(error, isA<LiveSyncErrorGlitch>());
      expect(client.aborted, true);
    },
  );
  test(
    'large responses decode in a worker without capturing the HTTP client',
    () async {
      final body = {'value': List.filled(100000, 'x').join()};
      final api = LiveSyncApiGlitch(
        MockClient((_) async => http.Response(jsonEncode(body), 200)),
      );
      expect(await api.request('https://sync.example', 'snapshot'), body);
    },
  );

  test(
    'gzip responses decode away from UI and enforce the decoded limit',
    () async {
      final body = {'value': List.filled(100000, 'x').join()};
      final api = LiveSyncApiGlitch(
        MockClient(
          (_) async => http.Response.bytes(
            gzip.encode(utf8.encode(jsonEncode(body))),
            200,
            headers: {'content-encoding': 'gzip'},
          ),
        ),
      );
      expect(
        await api.request('https://sync.example', 'push', protocol: 3),
        body,
      );
      final oversized = LiveSyncApiGlitch(
        MockClient(
          (_) async => http.Response.bytes(
            gzip.encode(List.filled(16777217, 32)),
            200,
            headers: {'content-encoding': 'gzip'},
          ),
        ),
      );
      await expectLater(
        oversized.request('https://sync.example', 'push', protocol: 3),
        throwsA(isA<LiveSyncErrorGlitch>()),
      );
    },
  );

  Map<String, dynamic> session({String account = 'A', bool expired = false}) =>
      {
        'account_id': account,
        'device_id': 'device-$account',
        'email': '$account@example.com',
        'is_admin': account == 'A',
        'access_token': 'access-$account',
        'refresh_token': 'refresh-$account',
        'access_expires': DateTime.now()
            .add(Duration(minutes: expired ? -1 : 15))
            .toUtc()
            .toIso8601String(),
        'refresh_expires': DateTime.now()
            .add(const Duration(days: 30))
            .toUtc()
            .toIso8601String(),
      };

  for (final feature in [
    'field_delta_v1',
    'snapshot_kinds_v1',
    'e2ee_state_known_v1',
  ]) {
    for (final disappears in [false, true]) {
      test(
        '$feature retries only after capability disappears: $disappears',
        () async {
          var infos = 0;
          final requests = <http.Request>[];
          final path = switch (feature) {
            'snapshot_kinds_v1' => 'snapshot',
            'e2ee_state_known_v1' => 'e2ee-fresh/state',
            _ => 'push',
          };
          final body = <String, dynamic>{
            if (feature == 'snapshot_kinds_v1') 'kinds': ['settings'],
            if (feature == 'e2ee_state_known_v1')
              'known': {'generation': 1, 'version': 3, 'hash': 'fixture'},
            if (feature == 'field_delta_v1') ...{
              'id': 'same-id',
              'sequence': '2',
              'cursor': '1',
              'groups': [],
            },
          };
          final container = ProviderContainer(
            overrides: [
              liveSyncStoreProviderGlitch.overrideWithValue(
                LiveSyncStoreGlitch(
                  read: () async => jsonEncode({
                    'server': 'https://sync.example',
                    'session': session(),
                  }),
                  write: (_) async {},
                  readMode: () async => true,
                  writeMode: (_) async {},
                ),
              ),
              liveSyncApiProviderGlitch.overrideWithValue(
                LiveSyncApiGlitch(
                  MockClient((request) async {
                    if (request.url.path.endsWith('/info')) {
                      infos++;
                      return http.Response(
                        jsonEncode({
                          'protocol': 3,
                          'capabilities': [
                            'sync_v3',
                            'accounts',
                            if (infos == 1 || !disappears) feature,
                          ],
                        }),
                        200,
                      );
                    }
                    requests.add(request);
                    if (requests.length == 1) {
                      return http.Response(
                        jsonEncode({
                          'error': feature == 'e2ee_state_known_v1'
                              ? 'invalid_e2ee'
                              : 'invalid_request',
                        }),
                        400,
                      );
                    }
                    return http.Response('{}', 200);
                  }),
                ),
              ),
            ],
          );
          addTearDown(container.dispose);
          final account = container.read(
            liveSyncAccountProviderGlitch.notifier,
          );
          await account.negotiate();
          final scope = container
              .read(liveSyncAccountProviderGlitch)
              .session!
              .scope;
          final call = account.request(
            scope,
            path,
            method: 'POST',
            body: body,
            features: feature == 'field_delta_v1'
                ? {'field_delta_v1', 'compact_receipt_v1'}
                : {},
          );
          if (disappears) {
            expect(await call, isEmpty);
            expect(requests, hasLength(2));
            if (feature == 'field_delta_v1') {
              expect(requests[1].body, requests[0].body);
              expect(
                requests[1].headers['x-live-sync-features'],
                contains('compact_receipt_v1'),
              );
              expect(
                requests[1].headers['x-live-sync-features'],
                isNot(contains('field_delta_v1')),
              );
            } else {
              expect(jsonDecode(requests[1].body), isEmpty);
            }
          } else {
            await expectLater(call, throwsA(isA<LiveSyncErrorGlitch>()));
            expect(requests, hasLength(1));
          }
          expect(infos, 2);
        },
      );
    }
  }

  test('SAS rejects a stale token or old capability without contacting the pairing endpoint', () async {
    var capability = ['e2ee_devices_v1'];
    var sent = 0;
    final container = ProviderContainer(
      overrides: [
        liveSyncStoreProviderGlitch.overrideWithValue(
          LiveSyncStoreGlitch(
            read: () async => jsonEncode({
              'server': 'https://sync.example',
              'session': session(),
            }),
            write: (_) async {},
            readMode: () async => true,
            writeMode: (_) async {},
          ),
        ),
        liveSyncApiProviderGlitch.overrideWithValue(
          LiveSyncApiGlitch(
            MockClient((request) async {
              if (request.url.path.endsWith('/info')) {
                return http.Response(
                  jsonEncode({
                    'protocol': 3,
                    'capabilities': ['sync_v3', 'accounts', ...capability],
                  }),
                  200,
                );
              }
              expect(request.url.path, endsWith('/e2ee-fresh/state'));
              expect(request.headers['Authorization'], 'Bearer access-A');
              sent++;
              return http.Response('{}', 200);
            }),
          ),
        ),
      ],
    );
    addTearDown(container.dispose);
    final account = container.read(liveSyncAccountProviderGlitch.notifier);
    await account.negotiate();
    final current = container.read(liveSyncAccountProviderGlitch).session!;
    expect(account.supportsE2eeDevices, false);
    await expectLater(
      account.pairingRequest(current, 'state', {}),
      throwsA(isA<LiveSyncErrorGlitch>()),
    );
    capability = ['e2ee_sas_v1'];
    await account.negotiate(refresh: true);
    expect(account.supportsE2eeDevices, false);
    capability = ['e2ee_sas_v1', 'e2ee_fresh_v1'];
    await account.negotiate(refresh: true);
    expect(account.supportsE2eeDevices, true);
    expect(account.supportsE2eeReset, false);
    await expectLater(
      account.pairingRequest(current, 'reset', {}),
      throwsA(isA<LiveSyncErrorGlitch>()),
    );
    capability = [...capability, 'e2ee_reset_v1'];
    await account.negotiate(refresh: true);
    expect(account.supportsE2eeReset, true);
    expect(account.supportsE2eeResetPasskey, false);
    await expectLater(
      account.pairingRequest(current, 'reset-start', {}),
      throwsA(isA<LiveSyncErrorGlitch>()),
    );
    final stale = LiveSyncSessionGlitch(current.server, {
      ...current.data,
      'access_token': 'expired',
    });
    await expectLater(
      account.pairingRequest(stale, 'state', {}),
      throwsA(isA<LiveSyncErrorGlitch>()),
    );
    expect(sent, 0);
    await account.pairingRequest(current, 'state', {});
    expect(sent, 1);
  });

  test(
    'reset passkey stays bound to the session, even after a lost exchange',
    () async {
      const server = 'https://sync.example';
      final flow = newE2eeCodeGlitch(), proof = newE2eeCodeGlitch();
      var challenge = '', exchanges = 0, cancels = 0;
      final snapshot = E2eeSnapshotGlitch({
        'domain': e2eeVaultDomainGlitch,
        'generation': 2,
        'version': 7,
        'verify_key': newE2eeCodeGlitch(),
        'vault': newE2eeCodeGlitch(),
        'recovery': 'A' * 80,
      });
      final container = ProviderContainer(
        overrides: [
          liveSyncStoreProviderGlitch.overrideWithValue(
            LiveSyncStoreGlitch(
              read: () async =>
                  jsonEncode({'server': server, 'session': session()}),
              write: (_) async {},
              readMode: () async => true,
              writeMode: (_) async {},
            ),
          ),
          liveSyncApiProviderGlitch.overrideWithValue(
            LiveSyncApiGlitch(
              MockClient((request) async {
                http.Response ok(Object body) =>
                    http.Response(jsonEncode(body), 200);
                final route = request.url.pathSegments.last;
                switch (route) {
                  case 'info':
                    return ok({
                      'protocol': 3,
                      'capabilities': [
                        'accounts',
                        'sync_v3',
                        e2eeSasGlitch,
                        e2eeVaultDomainGlitch,
                        'e2ee_reset_v1',
                        'passkeys',
                        'e2ee_reset_passkey_v1',
                      ],
                    });
                  case 'logout':
                    return ok({});
                  case 'login':
                    return ok(session(account: 'B'));
                  case 'devices':
                    return ok({'devices': []});
                }
                expect(request.headers['Authorization'], 'Bearer access-A');
                final body = jsonDecode(request.body) as Map;
                switch (route) {
                  case 'reset-start':
                    challenge = body['code_challenge'] as String;
                    expect(body, {
                      'generation': 2,
                      'version': 7,
                      'code_challenge': challenge,
                    });
                    return ok({
                      'flow': flow,
                      'authorization_url': '$server/passkeys/app?flow=$flow',
                      'expires_in': 300,
                    });
                  case 'reset-exchange':
                    expect(body['flow'], flow);
                    final verifier = body['code_verifier'] as String;
                    expect(
                      base64Url
                          .encode(sha256.convert(ascii.encode(verifier)).bytes)
                          .replaceAll('=', ''),
                      challenge,
                    );
                    if (++exchanges == 1) throw const SocketException('lost');
                    return ok({'reset_proof': proof, 'expires_in': 90});
                  case 'reset-cancel':
                    expect(body, {'flow': flow});
                    cancels++;
                    return ok({});
                  default:
                    fail('Unexpected request: $route');
                }
              }),
            ),
          ),
        ],
      );
      addTearDown(container.dispose);
      final account = container.read(liveSyncAccountProviderGlitch.notifier);
      await account.negotiate();
      final original = container.read(liveSyncAccountProviderGlitch).session!;
      var active = true;
      Future<ResetVerificationGlitch?> verify(
        Future<bool> Function(Uri) open,
      ) => account.verifyResetPasskey(
        original,
        snapshot,
        openBrowser: open,
        active: () => active,
      );
      expect(
        await verify((_) async {
          active = false;
          return true;
        }),
        isNull,
      );
      active = true;
      final result = await verify(
        (url) async => url.toString() == '$server/passkeys/app?flow=$flow',
      );
      expect(result?.proof, proof);
      expect(exchanges, 2);
      expect(cancels, 1);
      expect(
        container.read(liveSyncAccountProviderGlitch).session,
        same(original),
      );
      await account.cancelResetPasskey(original, flow);
      expect(
        await verify((_) async {
          await account.logout();
          await account.login(server, 'B', 'fixture', 'B');
          return true;
        }),
        isNull,
      );
      await account.negotiate();
      expect(
        container.read(liveSyncAccountProviderGlitch).session?.accountId,
        'B',
      );
      expect(exchanges, 2);
      expect(cancels, 2);
    },
  );

  test(
    'renaming login ID preserves tokens, account scope and stored login',
    () async {
      String? stored = jsonEncode({
        'server': 'https://sync.example',
        'session': session(),
      });
      final container = ProviderContainer(
        overrides: [
          liveSyncStoreProviderGlitch.overrideWithValue(
            LiveSyncStoreGlitch(
              read: () async => stored,
              write: (value) async => stored = value,
              readMode: () async => true,
              writeMode: (_) async {},
            ),
          ),
          liveSyncApiProviderGlitch.overrideWithValue(
            LiveSyncApiGlitch(
              MockClient((request) async {
                if (request.url.path.endsWith('/info')) {
                  return http.Response(
                    '{"protocol":3,"capabilities":["sync_v3","accounts","login_id"]}',
                    200,
                  );
                }
                expect(request.method, 'PATCH');
                expect(request.headers['Authorization'], 'Bearer access-A');
                expect(jsonDecode(request.body), {
                  'username': 'new_name',
                  'password': 'password',
                });
                return http.Response(
                  '{"account_id":"A","email":"new_name"}',
                  200,
                );
              }),
            ),
          ),
        ],
      );
      addTearDown(container.dispose);
      final account = container.read(liveSyncAccountProviderGlitch.notifier);
      await account.ready;
      final before = container.read(liveSyncAccountProviderGlitch).session!;
      await account.renameAccount('new_name', 'password');
      final after = container.read(liveSyncAccountProviderGlitch).session!;
      expect(after.scope, before.scope);
      expect(after.accessToken, before.accessToken);
      expect(after.refreshToken, before.refreshToken);
      expect(after.email, 'new_name');
      expect(jsonDecode(stored!)['session']['email'], 'new_name');
    },
  );

  test(
    'changing the password keeps the session, tokens and stored login',
    () async {
      String? stored = jsonEncode({
        'server': 'https://sync.example',
        'session': session(),
      });
      var changed = false;
      final container = ProviderContainer(
        overrides: [
          liveSyncStoreProviderGlitch.overrideWithValue(
            LiveSyncStoreGlitch(
              read: () async => stored,
              write: (value) async => stored = value,
              readMode: () async => true,
              writeMode: (_) async {},
            ),
          ),
          liveSyncApiProviderGlitch.overrideWithValue(
            LiveSyncApiGlitch(
              MockClient((request) async {
                if (request.url.path.endsWith('/info')) {
                  return http.Response(
                    '{"protocol":3,"capabilities":["sync_v3","accounts","login_id"]}',
                    200,
                  );
                }
                expect(request.method, 'POST');
                expect(request.url.path, endsWith('/password'));
                expect(request.headers['Authorization'], 'Bearer access-A');
                final body = jsonDecode(request.body) as Map<String, dynamic>;
                if (body['new_password'] == 'short') {
                  return http.Response('{"error":"invalid_password"}', 400);
                }
                expect(body, {
                  'password': 'old password that is long',
                  'new_password': 'new password that is long enough',
                });
                changed = true;
                return http.Response('{"ok":true}', 200);
              }),
            ),
          ),
        ],
      );
      addTearDown(container.dispose);
      final account = container.read(liveSyncAccountProviderGlitch.notifier);
      await account.ready;
      final before = container.read(liveSyncAccountProviderGlitch).session!;
      await account.changePassword('old password that is long', 'short');
      expect(
        container.read(liveSyncAccountProviderGlitch).error,
        'invalid_password',
      );
      expect(changed, false);
      await account.changePassword(
        'old password that is long',
        'new password that is long enough',
      );
      expect(changed, true);
      final state = container.read(liveSyncAccountProviderGlitch);
      expect(state.error, isNull);
      final after = state.session!;
      expect(after.scope, before.scope);
      expect(after.accessToken, before.accessToken);
      expect(after.refreshToken, before.refreshToken);
      expect(jsonDecode(stored!)['session']['access_token'], 'access-A');
    },
  );

  test(
    'legacy device upgrades in place and durable keys avoid refresh',
    () async {
      String? stored = jsonEncode({
        'server': 'https://sync.example',
        'session': session(),
      });
      String? key;
      var upgraded = 0;
      var settingsGroups = false, handshakes = 0;
      var v2 = true, v3 = true;
      var extendedSettings = false,
          extensionReading = false,
          pageTranslate = false;
      final container = ProviderContainer(
        overrides: [
          liveSyncStoreProviderGlitch.overrideWithValue(
            LiveSyncStoreGlitch(
              read: () async => stored,
              write: (value) async => stored = value,
              readMode: () async => true,
              writeMode: (_) async {},
            ),
          ),
          liveSyncApiProviderGlitch.overrideWithValue(
            LiveSyncApiGlitch(
              MockClient((request) async {
                final path = request.url.path;
                Map<String, dynamic> result;
                if (path.endsWith('/info')) {
                  handshakes++;
                  result = {
                    'protocol': 3,
                    'capabilities': [
                      'accounts',
                      'device_keys',
                      if (v2) 'sync_v2',
                      if (v3) 'sync_v3',
                      'manga_upscale',
                      if (extendedSettings) 'realcugan',
                      if (extendedSettings) 'janai_span',
                      if (extendedSettings) 'reader_keys',
                      if (settingsGroups) 'settings_groups',
                      if (extendedSettings) 'extended_settings',
                      if (extendedSettings) 'glitch_settings_2',
                      if (extensionReading) 'extension_reading',
                      if (extensionReading) 'extension_upscale',
                      if (extensionReading) 'reader_both_edges',
                      if (pageTranslate) 'page_translate',
                      if (pageTranslate) 'title_reader_settings',
                      if (pageTranslate) 'browse_layout',
                    ],
                  };
                } else if (path.endsWith('/device-key')) {
                  expect(request.headers['Authorization'], 'Bearer access-A');
                  key = jsonDecode(request.body)['api_key'] as String;
                  upgraded++;
                  result = {'ok': true, 'device_id': 'device-A'};
                } else {
                  expect(path.endsWith('/account'), true);
                  expect(request.headers['Authorization'], 'Bearer $key');
                  result = {'account_id': 'A'};
                }
                return http.Response(jsonEncode(result), 200);
              }),
            ),
          ),
        ],
      );
      addTearDown(container.dispose);
      final account = container.read(liveSyncAccountProviderGlitch.notifier);
      await account.ready;
      final scope = container
          .read(liveSyncAccountProviderGlitch)
          .session!
          .scope;
      await account.request(scope, 'account');
      await account.request(scope, 'account');
      expect(upgraded, 1);
      final saved = container.read(liveSyncAccountProviderGlitch).session!;
      expect(saved.scope, scope);
      expect(saved.accessToken, key);
      expect(saved.needsRefresh, false);
      expect(jsonDecode(stored!)['session']['api_key'], key);
      expect(account.supportsSettingsGroups, false);
      final previousHandshakes = handshakes;
      settingsGroups = true;
      await account.negotiate();
      expect(handshakes, previousHandshakes);
      expect(account.supportsSettingsGroups, false);
      await account.negotiate(refresh: true);
      expect(handshakes, previousHandshakes + 1);
      expect(account.supportsSettingsGroups, true);
      expect(account.supportsExtendedSettings, false);
      expect(account.supportsExtensionReading, false);
      expect(account.supportsExtensionUpscale, false);
      expect(account.supportsReaderBothEdges, false);
      expect(account.supportsReaderKeys, false);
      extendedSettings = true;
      await account.negotiate(refresh: true);
      expect(account.supportsExtendedSettings, true);
      expect(account.supportsSettings2, true);
      expect(account.supportsExtensionReading, false);
      expect(account.supportsExtensionUpscale, false);
      expect(account.supportsReaderBothEdges, false);
      expect(account.supportsPageTranslate, false);
      expect(account.supportsBrowseLayout, false);
      pageTranslate = true;
      extensionReading = true;
      await account.negotiate(refresh: true);
      expect(account.supportsExtensionReading, true);
      expect(account.supportsExtensionUpscale, true);
      expect(account.supportsReaderBothEdges, true);
      expect(account.supportsPageTranslate, true);
      expect(account.supportsBrowseLayout, true);
      pageTranslate = false;
      await account.negotiate(refresh: true);
      expect(account.supportsPageTranslate, false);
      expect(account.supportsBrowseLayout, false);
      expect(account.supportsRemoteUpscale, false);
      expect(account.supportsReaderKeys, true);
      expect(account.syncProtocol, 3);
      v3 = true;
      pageTranslate = true;
      await account.negotiate(refresh: true);
      expect(account.syncProtocol, 3);
      expect(account.supportsTitleReaderSettings, true);
      v2 = false;
      await account.negotiate(refresh: true);
      expect(account.syncProtocol, 3);
      expect(account.supportsSettingsGroups, true);
      expect(account.supportsPageTranslate, true);
      expect(account.supportsBrowseLayout, true);
      v3 = false;
      await expectLater(
        account.negotiate(refresh: true),
        throwsA(
          isA<LiveSyncErrorGlitch>().having(
            (e) => e.code,
            'code',
            'incompatible_server',
          ),
        ),
      );
    },
  );

  test('Passkey browser flow binds exchange to the app and stores only its own session', () async {
    String? stored;
    String? challenge;
    var opened = false;
    var exchanges = 0;
    final flow = List.filled(43, 'a').join();
    final container = ProviderContainer(
      overrides: [
        liveSyncStoreProviderGlitch.overrideWithValue(
          LiveSyncStoreGlitch(
            read: () async => null,
            write: (value) async => stored = value,
            readMode: () async => false,
            writeMode: (_) async {},
          ),
        ),
        liveSyncApiProviderGlitch.overrideWithValue(
          LiveSyncApiGlitch(
            MockClient((request) async {
              final path = request.url.path;
              Map<String, dynamic> data;
              if (path.endsWith('/info')) {
                data = {
                  'protocol': 3,
                  'capabilities': ['accounts', 'sync_v3', 'passkeys'],
                };
              } else if (path.endsWith('/passkeys/start')) {
                final body = jsonDecode(request.body) as Map;
                expect(body.containsKey('provider'), false);
                expect(body['code_verifier'], isNull);
                challenge = body['code_challenge'] as String;
                expect(base64Url.decode('$challenge=').length, 32);
                data = {
                  'flow': flow,
                  'authorization_url':
                      'https://sync.example/passkeys/app?flow=$flow',
                };
              } else if (path.endsWith('/passkeys/exchange')) {
                expect(opened, isTrue);
                final body = jsonDecode(request.body) as Map;
                expect(body['flow'], flow);
                expect(
                  base64UrlEncode(
                    sha256
                        .convert(ascii.encode(body['code_verifier'] as String))
                        .bytes,
                  ).replaceAll('=', ''),
                  challenge,
                );
                data = exchanges++ == 0 ? {'pending': true} : session();
              } else if (path.endsWith('/devices')) {
                expect(request.headers['Authorization'], 'Bearer access-A');
                data = {'devices': []};
              } else {
                throw StateError('Unexpected request');
              }
              return http.Response(jsonEncode(data), 200);
            }),
          ),
        ),
      ],
    );
    addTearDown(container.dispose);
    final account = container.read(liveSyncAccountProviderGlitch.notifier);
    await account.loginWithPasskey(
      'https://sync.example',
      'Android',
      openBrowser: (uri) async {
        expect(uri.origin, 'https://sync.example');
        expect(uri.queryParameters, {'flow': flow});
        opened = true;
        return true;
      },
    );
    expect(
      container.read(liveSyncAccountProviderGlitch).session?.accountId,
      'A',
    );
    expect(container.read(liveSyncAccountProviderGlitch).error, isNull);
    expect(exchanges, 2);
    expect(stored, contains('refresh-A'));
    expect(stored, isNot(contains(challenge!)));
  });

  for (final scenario in ['redirect', 'cancel', 'unsupported', 'expired']) {
    test('Passkey $scenario cannot leave an authenticated app session', () async {
      var opened = false, revoked = false;
      String? stored;
      late LiveSyncAccountGlitch account;
      final flow = List.filled(43, 'b').join();
      final container = ProviderContainer(
        overrides: [
          liveSyncStoreProviderGlitch.overrideWithValue(
            LiveSyncStoreGlitch(
              read: () async => null,
              write: (value) async => stored = value,
              readMode: () async => false,
              writeMode: (_) async {},
            ),
          ),
          liveSyncApiProviderGlitch.overrideWithValue(
            LiveSyncApiGlitch(
              MockClient((request) async {
                final path = request.url.path;
                if (path.endsWith('/info')) {
                  return http.Response(
                    jsonEncode({
                      'protocol': 3,
                      'capabilities': [
                        'accounts',
                        'sync_v3',
                        if (scenario != 'unsupported') 'passkeys',
                      ],
                    }),
                    200,
                  );
                }
                if (path.endsWith('/passkeys/start')) {
                  return http.Response(
                    jsonEncode({
                      'flow': flow,
                      'authorization_url':
                          'https://${scenario == 'redirect' ? 'attacker.example' : 'sync.example'}/passkeys/app?flow=$flow',
                    }),
                    200,
                  );
                }
                if (path.endsWith('/passkeys/exchange')) {
                  if (scenario == 'expired') {
                    return http.Response('{"error":"passkey_expired"}', 400);
                  }
                  account.cancelPasskey();
                  return http.Response(jsonEncode(session()), 200);
                }
                if (path.endsWith('/logout')) {
                  revoked = true;
                  return http.Response('{}', 200);
                }
                throw StateError('Unexpected request');
              }),
            ),
          ),
        ],
      );
      addTearDown(container.dispose);
      account = container.read(liveSyncAccountProviderGlitch.notifier);
      await account.loginWithPasskey(
        'https://sync.example',
        'Android',
        openBrowser: (_) async {
          opened = true;
          return true;
        },
      );
      expect(stored, isNull);
      expect(container.read(liveSyncAccountProviderGlitch).session, isNull);
      expect(opened, scenario == 'cancel' || scenario == 'expired');
      if (scenario == 'unsupported' || scenario == 'expired') {
        expect(
          container.read(liveSyncAccountProviderGlitch).error,
          scenario == 'unsupported' ? 'passkey_unavailable' : 'passkey_expired',
        );
      }
      expect(revoked, scenario == 'cancel');
    });
  }

  test('Server scheme is the one entered and is never downgraded', () async {
    expect(
      normalizeLiveSyncServerGlitch('sync.example'),
      'https://sync.example',
    );
    expect(
      normalizeLiveSyncServerGlitch('sync.lan:8080'),
      'https://sync.lan:8080',
    );
    expect(normalizeLiveSyncServerGlitch(''), defaultLiveSyncServerGlitch);
    final requests = <http.BaseRequest>[];
    final api = LiveSyncApiGlitch(
      MockClient((request) async {
        requests.add(request);
        return http.Response(
          '{}',
          request.url.scheme == 'https' ? 302 : 200,
          headers: {'location': 'http://sync.example/api/live/v3/push'},
        );
      }),
    );
    await api.request('http://sync.lan:8080', 'push', token: 'fixture');
    await expectLater(
      api.request('https://sync.example', 'push', token: 'fixture'),
      throwsA(isA<LiveSyncErrorGlitch>()),
    );
    expect(requests.map((request) => '${request.url}'), [
      'http://sync.lan:8080/api/live/v3/push',
      'https://sync.example/api/live/v3/push',
    ]);
    expect(requests.every((request) => !request.followRedirects), isTrue);
    for (final (server, socket) in [
      ('http://sync.lan:8080', 'ws://sync.lan:8080/api/live/v3/events'),
      ('https://sync.example', 'wss://sync.example/api/live/v3/events'),
    ]) {
      expect('${liveSyncEventsUriGlitch(server)}', socket);
    }
  });

  test(
    'HTTP and HTTPS origins; reject credentials, paths and incompatible server',
    () async {
      expect(
        normalizeLiveSyncServerGlitch(' https://sync.example/ '),
        'https://sync.example',
      );
      expect(
        normalizeLiveSyncServerGlitch('http://127.0.0.1:8080'),
        'http://127.0.0.1:8080',
      );
      expect(
        normalizeLiveSyncServerGlitch('http://192.168.0.10:55441/'),
        'http://192.168.0.10:55441',
      );
      expect(isInsecureLiveSyncServerGlitch('http://192.168.0.10:55441'), true);
      expect(isInsecureLiveSyncServerGlitch('http://localhost:55441'), false);
      expect(isInsecureLiveSyncServerGlitch('https://sync.example'), false);
      for (final address in [
        'ftp://sync.example',
        'https://user:pass@sync.example',
        'https://sync.example/path',
        'https://sync.example?token=x',
        'https://sync.example/#x',
      ]) {
        expect(
          () => normalizeLiveSyncServerGlitch(address),
          throwsA(isA<LiveSyncErrorGlitch>()),
        );
      }
      final api = LiveSyncApiGlitch(
        MockClient((request) async {
          expect(request.followRedirects, isFalse);
          expect(request.headers.containsKey('Authorization'), isFalse);
          return http.Response(
            '{"protocol":2,"capabilities":["sync_v3","accounts"]}',
            200,
          );
        }),
      );
      await expectLater(
        api.handshake('https://sync.example'),
        throwsA(isA<LiveSyncErrorGlitch>()),
      );
    },
  );

  test('empty server uses default and registration signs in without replacing a session', () async {
    final calls = <String>[];
    String? stored;
    final container = ProviderContainer(
      overrides: [
        liveSyncStoreProviderGlitch.overrideWithValue(
          LiveSyncStoreGlitch(
            read: () async => stored,
            write: (value) async => stored = value,
            readMode: () async => false,
            writeMode: (_) async {},
          ),
        ),
        liveSyncApiProviderGlitch.overrideWithValue(
          LiveSyncApiGlitch(
            MockClient((request) async {
              expect(request.url.origin, defaultLiveSyncServerGlitch);
              final path = request.url.path.split('/').last;
              calls.add(path);
              return http.Response(
                jsonEncode(switch (path) {
                  'info' => {
                    'protocol': 3,
                    'capabilities': ['accounts', 'sync_v3'],
                  },
                  'register' => {'ok': true},
                  'login' => session(),
                  'devices' => {'devices': []},
                  _ => throw StateError(path),
                }),
                path == 'register' ? 202 : 200,
              );
            }),
          ),
        ),
      ],
    );
    addTearDown(container.dispose);
    final account = container.read(liveSyncAccountProviderGlitch.notifier);
    await account.register(
      '  ',
      'A@example.com',
      'long enough password',
      device: 'Android',
    );
    expect(calls, ['info', 'register', 'login', 'devices']);
    expect(
      container.read(liveSyncAccountProviderGlitch).session?.server,
      defaultLiveSyncServerGlitch,
    );
    expect(stored, contains('refresh-A'));
    await account.register(
      '',
      'B@example.com',
      'long enough password',
      device: 'Android',
    );
    expect(container.read(liveSyncAccountProviderGlitch).error, 'logout_first');
    expect(calls, hasLength(4));
  });

  testWidgets(
    'personal works are scoped, deletion confirms and old servers remain usable',
    (tester) async {
      var supported = true, removed = false, deletes = 0;
      final auth = session();
      final scope = LiveSyncSessionGlitch('https://sync.example', auth).scope;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            liveSyncStoreProviderGlitch.overrideWithValue(
              LiveSyncStoreGlitch(
                read: () async => jsonEncode({
                  'server': 'https://sync.example',
                  'session': auth,
                }),
                write: (_) async {},
                readMode: () async => false,
                writeMode: (_) async {},
              ),
            ),
            liveSyncApiProviderGlitch.overrideWithValue(
              LiveSyncApiGlitch(
                MockClient((request) async {
                  final path = request.url.path.split('/').last;
                  if (path == 'info') {
                    return http.Response(
                      jsonEncode({
                        'protocol': 3,
                        'capabilities': [
                          'accounts',
                          'sync_v3',
                          if (supported) 'account_works',
                        ],
                      }),
                      200,
                    );
                  }
                  expect(path, 'works');
                  expect(request.headers['Authorization'], 'Bearer access-A');
                  if (request.method == 'DELETE') {
                    expect(jsonDecode(request.body), {
                      'source_key': 'source',
                      'url': '/work',
                    });
                    deletes++;
                    removed = true;
                    return http.Response('{"ok":true,"removed":101}', 200);
                  }
                  return http.Response(
                    jsonEncode({
                      'works': [
                        if (!removed)
                          {
                            'source_key': 'source',
                            'url': '/work',
                            'name': 'Example work',
                            'source_name': 'Source',
                            'read_chapters': 12,
                            'synced_chapters': 100,
                          },
                      ],
                      'has_more': false,
                    }),
                    200,
                  );
                }),
              ),
            ),
          ],
          child: MaterialApp(home: LiveSyncWorksScreenGlitch(scope: scope)),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Example work'), findsOneWidget);
      expect(find.textContaining('12 / 100'), findsOneWidget);
      await tester.tap(find.byTooltip('Delete server records'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(deletes, 0);
      await tester.tap(find.byTooltip('Delete server records'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
      await tester.pumpAndSettle();
      expect(deletes, 1);
      expect(find.text('No synced works.'), findsOneWidget);
      supported = false;
      await tester.tap(find.byTooltip('Refresh'));
      await tester.pumpAndSettle();
      expect(find.text('A server update is required.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  test('login, secure persistence, explicit Live Sync selection, account change, revoke and logout', () async {
    String? stored;
    bool live = false;
    var activeAccount = 'A';
    final paths = <String>[];
    final container = ProviderContainer(
      overrides: [
        liveSyncStoreProviderGlitch.overrideWithValue(
          LiveSyncStoreGlitch(
            read: () async => stored,
            write: (value) async => stored = value,
            readMode: () async => live,
            writeMode: (value) async => live = value,
          ),
        ),
        liveSyncApiProviderGlitch.overrideWithValue(
          LiveSyncApiGlitch(
            MockClient((request) async {
              final path = request.url.path.split('/').last;
              paths.add(path);
              expect(request.followRedirects, isFalse);
              final data = switch (path) {
                'info' => {
                  'protocol': 3,
                  'capabilities': ['accounts', 'sync_v3'],
                  'sync_ready': false,
                },
                'login' => session(account: activeAccount),
                'devices' => {
                  'devices': [
                    {
                      'id': 'device-$activeAccount',
                      'name': 'phone',
                      'last_seen': DateTime.now().toUtc().toIso8601String(),
                      'current': true,
                    },
                  ],
                },
                _ => {'ok': true},
              };
              return http.Response(jsonEncode(data), 200);
            }),
          ),
        ),
      ],
    );
    addTearDown(container.dispose);
    final account = container.read(liveSyncAccountProviderGlitch.notifier);
    await account.ready;
    await account.selectLive(true);
    expect(container.read(liveSyncAccountProviderGlitch).error, 'unauthorized');
    await account.login(
      'https://sync.example/',
      'a@example.com',
      'a long password',
      'phone',
    );
    expect(paths, ['info', 'login', 'devices']);
    expect(stored, contains('refresh-A'));
    expect(stored, isNot(contains('a long password')));
    expect(
      container.read(liveSyncAccountProviderGlitch).session!.scope,
      '["https://sync.example","A","device-A"]',
    );
    expect(live, isFalse);
    await account.selectLive(true);
    expect(container.read(liveSyncAccountProviderGlitch).error, isNull);
    expect(live, isTrue);
    await account.login('https://other.example', 'b@example.com', 'x', 'phone');
    expect(container.read(liveSyncAccountProviderGlitch).error, 'logout_first');
    expect(paths.length, 3);
    await account.revokeDevice('device-A');
    expect(container.read(liveSyncAccountProviderGlitch).session, isNull);
    expect(stored, isNot(contains('refresh-A')));
    activeAccount = 'B';
    await account.login('https://other.example', 'b@example.com', 'x', 'phone');
    expect(
      container.read(liveSyncAccountProviderGlitch).session!.scope,
      '["https://other.example","B","device-B"]',
    );
    await account.logout();
    expect(container.read(liveSyncAccountProviderGlitch).session, isNull);
    expect(stored, isNot(contains('refresh-B')));
    expect(
      paths.any((path) => ['mutations', 'changes', 'snapshot'].contains(path)),
      isFalse,
    );
  });

  test('refresh is single flight and revoked session is cleared', () async {
    String? stored = jsonEncode({
      'server': 'https://sync.example',
      'session': session(expired: true),
    });
    bool live = true;
    int refreshes = 0;
    bool revoked = false;
    final refreshing = Completer<void>();
    final container = ProviderContainer(
      overrides: [
        liveSyncStoreProviderGlitch.overrideWithValue(
          LiveSyncStoreGlitch(
            read: () async => stored,
            write: (value) async => stored = value,
            readMode: () async => live,
            writeMode: (value) async => live = value,
          ),
        ),
        liveSyncApiProviderGlitch.overrideWithValue(
          LiveSyncApiGlitch(
            MockClient((request) async {
              if (request.url.path.endsWith('/info')) {
                return http.Response(
                  '{"protocol":3,"capabilities":["sync_v3","accounts"]}',
                  200,
                );
              }
              if (request.url.path.endsWith('/refresh')) {
                refreshes++;
                await refreshing.future;
                return http.Response(jsonEncode(session()), 200);
              }
              return revoked
                  ? http.Response('{"error":"unauthorized"}', 401)
                  : http.Response('{"devices":[]}', 200);
            }),
          ),
        ),
      ],
    );
    addTearDown(container.dispose);
    final account = container.read(liveSyncAccountProviderGlitch.notifier);
    await account.ready;
    final first = account.refreshDevices();
    await Future<void>.delayed(Duration.zero);
    await account.refreshDevices();
    refreshing.complete();
    await first;
    expect(refreshes, 1);
    revoked = true;
    await account.refreshDevices();
    expect(container.read(liveSyncAccountProviderGlitch).session, isNull);
    expect(container.read(liveSyncAccountProviderGlitch).liveSelected, isTrue);
    await account.selectLive(false);
    expect(container.read(liveSyncAccountProviderGlitch).liveSelected, isFalse);
  });

  test('secure storage failure never stores tokens in plaintext', () async {
    final paths = <String>[];
    bool failRead = true;
    final container = ProviderContainer(
      overrides: [
        liveSyncStoreProviderGlitch.overrideWithValue(
          LiveSyncStoreGlitch(
            read: () async {
              if (failRead) throw StateError('unavailable');
              return null;
            },
            write: (_) async => throw StateError('unavailable'),
            readMode: () async => false,
            writeMode: (_) async {},
          ),
        ),
        liveSyncApiProviderGlitch.overrideWithValue(
          LiveSyncApiGlitch(
            MockClient((request) async {
              final path = request.url.path.split('/').last;
              paths.add(path);
              return http.Response(
                jsonEncode(switch (path) {
                  'info' => {
                    'protocol': 3,
                    'capabilities': ['accounts', 'sync_v3'],
                  },
                  'login' => session(),
                  _ => {'ok': true},
                }),
                200,
              );
            }),
          ),
        ),
      ],
    );
    addTearDown(container.dispose);
    final account = container.read(liveSyncAccountProviderGlitch.notifier);
    await account.ready;
    await account.login('https://sync.example', 'a', 'b', 'c');
    expect(paths, isEmpty);
    failRead = false;
    await account.login('https://sync.example', 'a', 'b', 'c');
    expect(paths, ['info', 'login', 'logout']);
    expect(container.read(liveSyncAccountProviderGlitch).session, isNull);
    expect(
      container.read(liveSyncAccountProviderGlitch).error,
      'secure_storage',
    );
  });

  test(
    'a secret that reads back empty in live mode is retried, not signed out',
    () async {
      final paths = <String>[];
      final writes = <String>[];
      var empty = 2;
      final stored = jsonEncode({
        'server': 'https://sync.example',
        'session': session(),
      });
      final container = ProviderContainer(
        overrides: [
          liveSyncStoreProviderGlitch.overrideWithValue(
            LiveSyncStoreGlitch(
              read: () async => empty-- > 0 ? null : stored,
              write: (value) async => writes.add(value),
              readMode: () async => true,
              writeMode: (_) async {},
            ),
          ),
          liveSyncApiProviderGlitch.overrideWithValue(
            LiveSyncApiGlitch(
              MockClient((request) async {
                paths.add(request.url.path.split('/').last);
                return http.Response(jsonEncode({'ok': true}), 200);
              }),
            ),
          ),
        ],
      );
      addTearDown(container.dispose);
      final account = container.read(liveSyncAccountProviderGlitch.notifier);
      await account.ready;
      var state = container.read(liveSyncAccountProviderGlitch);
      expect(state.loaded, isTrue);
      expect(state.liveSelected, isTrue);
      expect(state.session, isNull);
      expect(state.error, 'secure_storage');
      await expectLater(
        account.request(
          jsonEncode(['https://sync.example', 'A', 'device-A']),
          'pull',
        ),
        throwsA(isA<LiveSyncErrorGlitch>()),
      );
      await account.retryStorage();
      expect(container.read(liveSyncAccountProviderGlitch).session, isNull);
      final deadline = DateTime.now().add(const Duration(seconds: 30));
      while (container.read(liveSyncAccountProviderGlitch).session == null &&
          DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      state = container.read(liveSyncAccountProviderGlitch);
      expect(state.session?.deviceId, 'device-A');
      expect(state.error, isNull);
      expect(writes, isEmpty);
      expect(paths, isEmpty);
    },
  );

  test('a secret that stays empty still lets the user sign in again', () async {
    final paths = <String>[];
    final writes = <String>[];
    final container = ProviderContainer(
      overrides: [
        liveSyncStoreProviderGlitch.overrideWithValue(
          LiveSyncStoreGlitch(
            read: () async => null,
            write: (value) async => writes.add(value),
            readMode: () async => true,
            writeMode: (_) async {},
          ),
        ),
        liveSyncApiProviderGlitch.overrideWithValue(
          LiveSyncApiGlitch(
            MockClient((request) async {
              final path = request.url.path.split('/').last;
              paths.add(path);
              return http.Response(
                jsonEncode(switch (path) {
                  'info' => {
                    'protocol': 3,
                    'capabilities': ['accounts', 'sync_v3'],
                  },
                  'login' => session(),
                  _ => {'devices': <Object>[]},
                }),
                200,
              );
            }),
          ),
        ),
      ],
    );
    addTearDown(container.dispose);
    final account = container.read(liveSyncAccountProviderGlitch.notifier);
    await account.ready;
    expect(
      container.read(liveSyncAccountProviderGlitch).error,
      'secure_storage',
    );
    await account.refreshDevices();
    expect(writes, isEmpty);
    expect(
      container.read(liveSyncAccountProviderGlitch).error,
      'secure_storage',
    );
    await account.login('https://sync.example', 'a', 'b', 'c');
    expect(paths, ['info', 'login', 'devices']);
    expect(
      container.read(liveSyncAccountProviderGlitch).session?.deviceId,
      'device-A',
    );
    expect(writes, hasLength(1));
  });

  test(
    'unreadable mode fails closed, refresh cannot switch account scope',
    () async {
      bool modeError = true;
      final container = ProviderContainer(
        overrides: [
          liveSyncStoreProviderGlitch.overrideWithValue(
            LiveSyncStoreGlitch(
              read: () async => jsonEncode({
                'server': 'https://sync.example',
                'session': session(expired: true),
              }),
              write: (_) async {},
              readMode: () async {
                if (modeError) throw const FormatException();
                return false;
              },
              writeMode: (_) async {},
            ),
          ),
          liveSyncApiProviderGlitch.overrideWithValue(
            LiveSyncApiGlitch(
              MockClient(
                (request) async => request.url.path.endsWith('/info')
                    ? http.Response(
                        '{"protocol":3,"capabilities":["sync_v3","accounts"]}',
                        200,
                      )
                    : http.Response(jsonEncode(session(account: 'B')), 200),
              ),
            ),
          ),
        ],
      );
      addTearDown(container.dispose);
      final account = container.read(liveSyncAccountProviderGlitch.notifier);
      await account.ready;
      modeError = false;
      await account.refreshDevices();
      expect(
        container.read(liveSyncAccountProviderGlitch).error,
        'invalid_response',
      );
      expect(
        container.read(liveSyncAccountProviderGlitch).session!.accountId,
        'A',
      );
    },
  );
  test('overview stays scoped and rejects invalid statistics without changing sync mode', () async {
    var invalid = true;
    var requests = 0;
    final container = ProviderContainer(
      overrides: [
        liveSyncStoreProviderGlitch.overrideWithValue(
          LiveSyncStoreGlitch(
            read: () async => jsonEncode({
              'server': 'https://sync.example',
              'session': session(),
            }),
            write: (_) async {},
            readMode: () async => true,
            writeMode: (_) async {},
          ),
        ),
        liveSyncApiProviderGlitch.overrideWithValue(
          LiveSyncApiGlitch(
            MockClient((request) async {
              requests++;
              if (request.url.path.endsWith('/info')) {
                return http.Response(
                  '{"protocol":3,"version":"v0.1.8","capabilities":["sync_v3","accounts"]}',
                  200,
                );
              }
              expect(request.url.path.endsWith('/summary'), isTrue);
              expect(request.headers['Authorization'], 'Bearer access-A');
              return http.Response(
                jsonEncode({
                  'library_works': invalid ? -1 : 38,
                  'synced_chapters': 2487,
                  'read_chapters': 2246,
                }),
                200,
              );
            }),
          ),
        ),
      ],
    );
    addTearDown(container.dispose);
    final account = container.read(liveSyncAccountProviderGlitch.notifier);
    await account.ready;
    final scope = container.read(liveSyncAccountProviderGlitch).session!.scope;
    final provider = liveSyncOverviewProviderGlitch(scope);
    final subscription = container.listen(provider, (_, _) {});
    addTearDown(subscription.close);
    await expectLater(
      container.read(provider.future),
      throwsA(isA<LiveSyncErrorGlitch>()),
    );
    expect(container.read(liveSyncAccountProviderGlitch).liveSelected, isTrue);
    expect(container.read(liveSyncAccountProviderGlitch).error, isNull);
    invalid = false;
    container.invalidate(provider);
    final value = await container.read(provider.future);
    expect(value, (version: 'v0.1.8', works: 38, chapters: 2487, read: 2246));
    final before = requests;
    await expectLater(
      container.read(liveSyncOverviewProviderGlitch('another-account').future),
      throwsA(isA<LiveSyncErrorGlitch>()),
    );
    expect(requests, before);
  });

  for (final scenario in ['success', 'cancel', 'expired', 'leave']) {
    testWidgets('TV QR sign-in $scenario', (tester) async {
      debugIsTvOverride = true;
      addTearDown(() => debugIsTvOverride = null);
      await tester.binding.setSurfaceSize(const Size(960, 540));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final flow = List.filled(43, 'q').join();
      final exchange = Completer<http.Response>();
      String? stored;
      var revoked = false;
      final api = LiveSyncApiGlitch(
        MockClient((request) async {
          final path = request.url.path.split('/').last;
          if (path == 'exchange') return exchange.future;
          if (path == 'logout') revoked = true;
          return http.Response(
            jsonEncode(switch (path) {
              'info' => {
                'protocol': 3,
                'capabilities': ['accounts', 'sync_v3', 'passkeys'],
              },
              'start' => {
                'flow': flow,
                'authorization_url':
                    'https://sync.example/passkeys/app?flow=$flow',
              },
              'devices' => {'devices': []},
              'summary' => {
                'library_works': 0,
                'synced_chapters': 0,
                'read_chapters': 0,
              },
              _ => {'ok': true},
            }),
            200,
          );
        }),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            liveSyncDeviceNameProviderGlitch.overrideWith(
              _DeviceNameForTest.new,
            ),
            liveSyncApiProviderGlitch.overrideWithValue(api),
            liveSyncStoreProviderGlitch.overrideWithValue(
              LiveSyncStoreGlitch(
                read: () async => null,
                write: (value) async => stored = value,
                readMode: () async => false,
                writeMode: (_) async {},
              ),
            ),
          ],
          child: const MaterialApp(home: LiveSyncScreenGlitch()),
        ),
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byType(TextField).first,
        'https://sync.example',
      );
      final button = find.widgetWithText(
        OutlinedButton,
        'Sign in with phone QR',
      );
      await tester.scrollUntilVisible(
        button,
        250,
        scrollable: find
            .descendant(
              of: find.byType(ListView),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.pumpAndSettle();
      await tester.tap(button);
      await tester.pumpAndSettle();
      final qr = tester.widget<QrImageView>(find.byType(QrImageView));
      expect(
        tester
            .widget<LiveSyncQrGlitch>(find.byType(LiveSyncQrGlitch))
            .uri
            .toString(),
        'https://sync.example/passkeys/app?flow=$flow',
      );
      expect(qr.backgroundColor, Colors.white);
      final qrBounds = tester.getRect(find.byType(QrImageView));
      expect(qrBounds.top, greaterThanOrEqualTo(56));
      expect(qrBounds.bottom, lessThanOrEqualTo(540));
      expect(find.textContaining('registered passkey'), findsOneWidget);
      expect(tester.takeException(), isNull);
      if (scenario == 'cancel') {
        final cancel = find.widgetWithText(TextButton, 'Cancel sign-in');
        await tester.ensureVisible(cancel);
        Focus.of(tester.element(find.text('Cancel sign-in'))).requestFocus();
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pump();
        expect(find.byType(QrImageView), findsNothing);
      } else if (scenario == 'leave') {
        await tester.pumpWidget(const SizedBox());
      }
      exchange.complete(
        scenario == 'expired'
            ? http.Response('{"error":"passkey_expired"}', 400)
            : http.Response(jsonEncode(session()), 200),
      );
      await tester.pumpAndSettle();
      expect(find.byType(QrImageView), findsNothing);
      expect(stored, scenario == 'success' ? contains('refresh-A') : isNull);
      expect(revoked, scenario == 'cancel' || scenario == 'leave');
      if (scenario == 'success') {
        await tester.scrollUntilVisible(
          find.text('A@example.com'),
          -250,
          scrollable: find
              .descendant(
                of: find.byType(ListView),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        expect(find.text('A@example.com'), findsOneWidget);
      } else if (scenario == 'expired') {
        expect(tester.widget<OutlinedButton>(button).onPressed, isNotNull);
      }
      expect(tester.takeException(), isNull);
    });
  }

  for (final revokeCurrent in [false, true]) {
    testWidgets('device management (revoke current: $revokeCurrent)', (
      tester,
    ) async {
      var deviceLoads = 0;
      var summaryLoads = 0;
      final devices = [
        {
          'id': 'device-A',
          'name': 'Test phone with a long device name',
          'last_seen': DateTime.now().toUtc().toIso8601String(),
          'current': true,
        },
        {
          'id': 'device-B',
          'name': 'Other tablet',
          'last_seen': DateTime.now().toUtc().toIso8601String(),
          'current': false,
        },
      ];
      final api = LiveSyncApiGlitch(
        MockClient((request) async {
          final path = request.url.path.split('/').last;
          if (path == 'devices') deviceLoads++;
          if (path == 'summary') summaryLoads++;
          if (request.method == 'DELETE') {
            expect(
              path,
              isIn(revokeCurrent ? ['device-A', 'device-B'] : ['device-B']),
            );
            devices.removeWhere((device) => device['id'] == path);
          }
          if (path == 'login') {
            final data = jsonDecode(request.body) as Map;
            expect(data['email'], 'reader@example.com');
            expect(data['password'], 'long local test password');
            expect(data['device_name'], 'Test model');
          }
          return http.Response(
            jsonEncode(switch (path) {
              'info' => {
                'protocol': 3,
                'version': 'v0.1.8',
                'capabilities': ['accounts', 'sync_v3'],
              },
              'summary' => {
                'library_works': 38,
                'synced_chapters': 2487,
                'read_chapters': 2245 + summaryLoads,
              },
              'login' => session(),
              'devices' => {'devices': devices},
              _ => {'ok': true},
            }),
            200,
          );
        }),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            liveSyncDeviceNameProviderGlitch.overrideWith(
              _DeviceNameForTest.new,
            ),
            liveSyncApiProviderGlitch.overrideWithValue(api),
            liveSyncStoreProviderGlitch.overrideWithValue(
              LiveSyncStoreGlitch(
                read: () async => null,
                write: (_) async {},
                readMode: () async => false,
                writeMode: (_) async {},
              ),
            ),
          ],
          child: const MaterialApp(home: LiveSyncScreenGlitch()),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        tester.widget<SwitchListTile>(find.byType(SwitchListTile)).onChanged,
        isNull,
      );
      final fields = find.byType(TextField);
      await tester.enterText(fields.at(0), 'https://sync.example');
      await tester.enterText(fields.at(1), 'reader@example.com');
      await tester.enterText(fields.at(2), 'long local test password');
      await tester.ensureVisible(find.widgetWithText(FilledButton, 'Sign in'));
      await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
      await tester.pumpAndSettle();
      expect(find.text('A@example.com'), findsOneWidget);
      expect(find.text('Administrator'), findsOneWidget);
      expect(find.text('Test phone with a long device name'), findsNothing);
      expect(find.text('Other tablet'), findsNothing);
      expect(find.byType(TextFormField), findsNothing);
      final refresh = find.descendant(
        of: find.byTooltip('Refresh statistics'),
        matching: find.byType(Icon),
      );
      await tester.scrollUntilVisible(
        find.byTooltip('Refresh statistics'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(find.text('Server version · v0.1.8'), findsOneWidget);
      expect(find.text('38'), findsOneWidget);
      expect(find.text('2,487'), findsOneWidget);
      expect(find.text('2,246'), findsOneWidget);
      expect(summaryLoads, 1);
      await tester.tap(refresh);
      await tester.pumpAndSettle();
      expect(find.text('2,247'), findsOneWidget);
      expect(summaryLoads, 2);
      expect(tester.takeException(), isNull);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      tester.platformDispatcher.textScaleFactorTestValue = 1.5;
      for (final size in [const Size(320, 740), const Size(1280, 900)]) {
        await tester.binding.setSurfaceSize(size);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(
          tester.getSize(find.byType(ListView)).width,
          lessThanOrEqualTo(640),
        );
      }
      expect(summaryLoads, 2);
      await tester.ensureVisible(find.text('Devices'));
      await tester.tap(find.text('Devices'));
      await tester.pumpAndSettle();
      expect(find.byType(LiveSyncDevicesScreenGlitch), findsOneWidget);
      expect(find.text('Test phone with a long device name'), findsOneWidget);
      expect(find.text('Other tablet'), findsOneWidget);
      expect(find.textContaining('This device'), findsOneWidget);
      final beforeRefresh = deviceLoads;
      await tester.tap(find.byTooltip('Refresh'));
      await tester.pumpAndSettle();
      expect(deviceLoads, beforeRefresh + 1);
      for (final size in [const Size(320, 740), const Size(1280, 900)]) {
        await tester.binding.setSurfaceSize(size);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }
      await tester.tap(
        find.descendant(
          of: find.widgetWithText(ListTile, 'Other tablet'),
          matching: find.byTooltip('Revoke session'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Other tablet'), findsNothing);
      if (revokeCurrent) {
        await tester.tap(find.byTooltip('Revoke session'));
        await tester.pumpAndSettle();
      } else {
        await tester.pageBack();
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Sign out'));
        await tester.tap(find.text('Sign out'));
        await tester.pumpAndSettle();
      }
      expect(find.byType(LiveSyncDevicesScreenGlitch), findsNothing);
      expect(find.widgetWithText(FilledButton, 'Sign in'), findsOneWidget);
      expect(find.text('Server version · v0.1.8'), findsNothing);
      expect(find.text('2,247'), findsNothing);
    });
  }
}

class _StalledClientGlitch extends http.BaseClient {
  bool aborted = false;
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    final response = Completer<http.StreamedResponse>();
    (request as http.Abortable).abortTrigger!.then((_) {
      aborted = true;
      response.completeError(http.RequestAbortedException(request.url));
    });
    return response.future;
  }
}
