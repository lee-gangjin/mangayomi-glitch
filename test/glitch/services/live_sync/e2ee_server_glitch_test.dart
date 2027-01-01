import 'package:flutter/foundation.dart';
import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:mangayomi/services/live_sync/account_glitch.dart';
import 'package:mangayomi/services/live_sync/e2ee_devices_glitch.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const server = String.fromEnvironment('LIVE_SYNC_E2EE_TEST_URL');
  test(
    'local v3 server fences password writes, approves and revokes',
    () async {
      if (!RegExp(r'^http://127\.0\.0\.1:[0-9]+$').hasMatch(server)) {
        throw StateError('loopback only');
      }
      final overrides = HttpOverrides.current;
      HttpOverrides.global = null;
      final client = http.Client(), sessions = <LiveSyncSessionGlitch>[];
      final api = LiveSyncApiGlitch(client);
      final identity = {
        'email': 'vault-${DateTime.now().microsecondsSinceEpoch}@example.com',
        'password': 'a sufficiently long test password',
      };
      addTearDown(() async {
        try {
          if (sessions.isNotEmpty) {
            await api.request(
              server,
              'account',
              method: 'DELETE',
              token: sessions.first.accessToken,
              body: {'password': identity['password']},
            );
          }
        } finally {
          client.close();
          HttpOverrides.global = overrides;
        }
      });
      final info = await api.handshake(server);
      expect(info['capabilities'], contains(e2eeSasGlitch));
      expect(info['capabilities'], contains(e2eeVaultDomainGlitch));
      expect(info['capabilities'], isNot(contains('e2ee_devices_v1')));
      await api.request(server, 'register', body: identity);
      Future<E2eeDeviceGlitch> login(String name) async {
        final s = LiveSyncSessionGlitch(
          server,
          await api.request(
            server,
            'login',
            body: {...identity, 'device_name': name},
          ),
        );
        sessions.add(s);
        return E2eeDeviceGlitch(
          server,
          s.accountId,
          s.deviceId,
          (path, body) => api.request(
            server,
            'e2ee-fresh/$path',
            body: body,
            token: s.accessToken,
          ),
          supportsStateKnown: (info['capabilities'] as List).contains('e2ee_state_known_v1'),
        );
      }

      final a = await login('first'), b = await login('second');
      final token = sessions.first.accessToken;
      final start = await api.request(server, 'snapshot', token: token);
      const setting = 'client.e2ee.ai_api_key.openai';
      final tombstone = await AesGcm.with256bits().encrypt(
        utf8.encode(jsonEncode({'v': '', 't': 42})),
        secretKey: SecretKey(List.filled(32, 1)),
        aad: utf8.encode('${a.account}\n$setting'),
      );
      final cleared = {
        'v': 1,
        'kdf': 'argon2id',
        'm': 65536,
        't': 3,
        'p': 1,
        'salt': base64Encode(List.filled(16, 2)),
        'n': base64Encode(tombstone.nonce),
        'c': base64Encode([...tombstone.cipherText, ...tombstone.mac.bytes]),
      };
      Future<List> push(
        int seq,
        String base, {
        Object? value = const {'ciphertext': 'archived'},
      }) async {
        final response = await api.request(
          server,
          'push',
          token: token,
          body: {
            'id': newE2eeCodeGlitch(),
            'sequence': '$seq',
            'cursor': start['cursor'],
            'library_epoch': start['library_epoch'],
            'groups': [
              {
                'entity': {'kind': 'settings', 'url': 'glitch'},
                'generation': '1',
                'work_generation': '1',
                'changes': [
                  {
                    'id': newE2eeCodeGlitch(),
                    'field': 'preference.$setting',
                    'base_revision': base,
                    'operation': 'set',
                    'value': {'value': value},
                  },
                  if (seq == 2)
                    {
                      'id': newE2eeCodeGlitch(),
                      'field': 'preference.client.future_setting',
                      'base_revision': '0',
                      'operation': 'set',
                      'value': {'value': 'allowed'},
                    },
                ],
              },
            ],
          },
        );
        return response['acks'] as List;
      }

      expect((await push(1, '0')).first['reason'], 'e2ee_sas_required');
      final state = await a.state(), seed = newE2eeCodeGlitch();
      expect((await a.state(known: state)).generation, 0);
      final race = await Future.wait([
        for (final d in [a, b])
          d
              .commit(state, seed, {setting: 'fake-2'})
              .then(
                (_) => true,
                onError: (Object e) {
                  if (e is! LiveSyncErrorGlitch) throw e;
                  return false;
                },
              ),
      ]);
      expect(race.where((v) => v), hasLength(1));
      final mixed = await push(2, '0');
      expect(mixed.first['reason'], 'e2ee_sas_required');
      expect(mixed.last['status'], 'accepted');
      final deletion = await push(3, '0', value: cleared);
      expect(deletion.single['reason'], 'e2ee_sas_required');
      expect(
        (await push(4, '0', value: null)).single['reason'],
        'e2ee_sas_required',
      );
      final stored = await b.state();
      expect((await b.read(stored, seed))[setting], 'fake-2');
      expect(stored.data.containsKey('legacy'), false);
      if ((info['capabilities'] as List).contains('e2ee_state_known_v1')) {
        final compact = await api.request(
          server,
          'e2ee-fresh/state',
          token: sessions[1].accessToken,
          body: {
            'known': {
              'generation': stored.generation,
              'version': stored.version,
              'hash': stored.knownHash,
            },
          },
        );
        expect(compact['unchanged'], true);
        for (final key in ['verify_key', 'vault', 'recovery']) {
          expect(compact.containsKey(key), false);
        }
        final restored = await b.state(known: stored);
        expect(await b.read(restored, seed), await b.read(stored, seed));
        final mismatch = await api.request(
          server,
          'e2ee-fresh/state',
          token: sessions[1].accessToken,
          body: {
            'known': {
              'generation': stored.generation,
              'version': stored.version,
              'hash': base64UrlEncode(List.filled(32, 0)).replaceAll('=', ''),
            },
          },
        );
        expect(mismatch['unchanged'], isNot(true));
        expect(mismatch['vault'], stored.vault);
        debugPrintSynchronously(
          'E2EE_KNOWN_METRICS full=${utf8.encode(jsonEncode(stored.data)).length} unchanged=${utf8.encode(jsonEncode(compact)).length}',
        );
      }
      final cancelled = await b.request(stored);
      await b.cancel(cancelled);
      final mismatch = await b.request(stored);
      final waiting = await a.state();
      final rejected = await a.challenge(
        waiting,
        seed,
        waiting.requests.single,
      );
      await b.advance(await b.state(), mismatch);
      await a.advance(await a.state(), rejected);
      await b.advance(await b.state(), mismatch);
      await a.advance(await a.state(), rejected);
      await a.reject(await a.state(), seed, rejected);
      expect((await b.state()).approvals, isEmpty);
      final invite = await b.request(stored);
      final pending = await a.state(known: stored);
      final pair = await a.challenge(pending, seed, pending.requests.single);
      await b.advance(await b.state(), invite);
      await a.advance(await a.state(), pair);
      expect(pair.digits, isNull);
      await b.advance(await b.state(), invite);
      await a.advance(await a.state(), pair);
      expect(pair.digits, matches(RegExp(r'^\d{6}$')));
      expect(pair.digits, invite.digits);
      expect((await b.state()).approvals, isEmpty);
      await a.approve(await a.state(), seed, pair);
      expect((await a.state()).approvals, isEmpty);
      expect(await b.accept(await b.state(), invite), seed);
      final next = newE2eeCodeGlitch();
      await a.commit(stored, seed, await a.read(stored, seed), newSeed: next);
      final rotated = await b.state(known: stored);
      expect(rotated.data.containsKey('legacy'), false);
      await expectLater(
        b.read(rotated, seed),
        throwsA(isA<E2eeFailureGlitch>()),
      );
      await expectLater(
        b.commit(stored, seed, {}),
        throwsA(isA<LiveSyncErrorGlitch>()),
      );
      expect(rotated.recovery, isNot(stored.recovery));
      expect((await b.read(rotated, next))[setting], 'fake-2');
      if (!(info['capabilities'] as List).contains('e2ee_reset_v1')) return;
      final waitingReset = await b.request(rotated);
      Future<E2eeSnapshotGlitch> reset(String password, String seed) =>
          b.commit(
            rotated,
            seed,
            {setting: 'after-reset'},
            reset: E2eeResetGlitch(
              password: password,
              token: sessions.last.accessToken,
              expires: b.now() + 270,
            ),
          );
      await expectLater(
        reset('incorrect', newE2eeCodeGlitch()),
        throwsA(
          isA<LiveSyncErrorGlitch>().having(
            (e) => e.code,
            'code',
            'invalid_credentials',
          ),
        ),
      );
      expect((await a.state()).vault, rotated.vault);
      final password = identity['password']!;
      final winners = await Future.wait([
        for (final key in [newE2eeCodeGlitch(), newE2eeCodeGlitch()])
          reset(password, key).then<String?>(
            (_) => key,
            onError: (Object e) {
              expect(
                e,
                isA<LiveSyncErrorGlitch>().having(
                  (e) => e.code,
                  'code',
                  'e2ee_conflict',
                ),
              );
              return null;
            },
          ),
      ]);
      final winningKey = winners.whereType<String>().single;
      final fresh = await a.state();
      expect(fresh.generation, rotated.generation + 1);
      expect(fresh.version, rotated.version + 1);
      expect(fresh.requests, isEmpty);
      expect(fresh.approvals, isEmpty);
      waitingReset.dispose();
      await expectLater(a.read(fresh, next), throwsA(isA<E2eeFailureGlitch>()));
      expect(await b.read(fresh, winningKey), {setting: 'after-reset'});
      final snapshot = await api.request(server, 'snapshot', token: token);
      expect(jsonEncode(snapshot), contains('allowed'));
    },
    skip: server.isEmpty,
  );
}
