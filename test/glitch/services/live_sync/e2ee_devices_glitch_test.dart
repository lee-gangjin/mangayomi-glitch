import 'dart:io';
import 'dart:convert';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/services/live_sync/e2ee_devices_glitch.dart';

import 'device_server_glitch.dart';

void main() {
  test('server supplied known hash vectors match raw ciphertext strings', () {
    final snapshot = E2eeSnapshotGlitch({
      'domain': e2eeVaultDomainGlitch,
      'generation': 1,
      'version': 1,
      'verify_key': 'AAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdHh8',
      'vault': 'c3ludGhldGljLXZhdWx0LTAwMDFzeW50aGV0aWMtdmF1bHQtMDAwMXN5bnRoZXRpYy12YXVsdC0wMDAx',
      'recovery': 'AAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdHh8gISIjJCUmJygpKissLS4vMDEyMzQ1Njc4OTo7',
      'requests': <Map<String, dynamic>>[],
      'approvals': <Map<String, dynamic>>[],
    });
    expect(snapshot.knownHash, 'TLjVAtYfAHgJjx2kxK328EDpDHRNq9QVqZ7DXtPtt5g');
    snapshot.data['recovery'] = '';
    expect(snapshot.knownHash, 'drW8P3wvWgEO07ypo8HTnrNgTw9p1BB02fDJuG3IIhY');
    expect(
      () => E2eeSnapshotGlitch(snapshot.data),
      throwsA(isA<E2eeFailureGlitch>()),
    );
  });

  test(
    'known ciphertext hash and unchanged metadata use the verified cache',
    () async {
      String bytes(int value, int length) =>
          base64UrlEncode(List.filled(length, value)).replaceAll('=', '');
      final cached = E2eeSnapshotGlitch({
        'domain': e2eeVaultDomainGlitch,
        'generation': 1,
        'version': 3,
        'verify_key': bytes(1, 32),
        'vault': bytes(2, 32),
        'recovery': bytes(3, 60),
        'requests': <Map<String, dynamic>>[],
        'approvals': <Map<String, dynamic>>[],
      });
      expect(cached.knownHash, 'pIvEzATe0BoOvWDXvHYerf5wdRnuRZTptT50o6jAeZo');
      for (final supported in [true, false]) {
        final calls = <Map<String, dynamic>>[];
        final device = E2eeDeviceGlitch('server', 'account', 'device', (
          path,
          body,
        ) async {
          calls.add(body);
          return supported
              ? {
                  'domain': e2eeVaultDomainGlitch,
                  'generation': 1,
                  'version': 3,
                  'unchanged': true,
                  'requests': <Map<String, dynamic>>[
                    {'id': 'fresh-request'},
                  ],
                  'approvals': <Map<String, dynamic>>[],
                }
              : cached.data;
        }, supportsStateKnown: supported);
        final state = await device.state(known: cached);
        expect(
          calls.single,
          supported
              ? {
                  'known': {
                    'generation': 1,
                    'version': 3,
                    'hash': cached.knownHash,
                  },
                }
              : {},
        );
        expect(state.vault, cached.vault);
        if (supported) expect(state.requests.single['id'], 'fresh-request');
      }
      for (final known in [cached, null]) {
        var requests = 0;
        final device = E2eeDeviceGlitch('server', 'account', 'device', (
          _,
          body,
        ) async {
          requests++;
          if (requests == 1) {
            return {
              'domain': e2eeVaultDomainGlitch,
              'generation': 1,
              'version': 4,
              'unchanged': true,
            };
          }
          expect(body, isEmpty);
          return cached.data;
        }, supportsStateKnown: true);
        expect((await device.state(known: known)).vault, cached.vault);
        expect(requests, 2);
      }
    },
  );
  test(
    'shared LiveSync X25519, HKDF, direction MAC and decimal vector',
    () async {
      final v = jsonDecode(
        File('test/glitch/services/live_sync/e2ee_sas_vectors.json')
            .readAsStringSync(),
      ) as Map;
      final t = (v['transcript'] as List).cast<Object>();
      List<int> decode(String s) => base64Url.decode(base64Url.normalize(s));
      final x = X25519(),
          key = await X25519().newKeyPairFromSeed(decode(v['request_private']));
      final dh = await x.sharedSecretKey(
        keyPair: key,
        remotePublicKey: SimplePublicKey(
          decode(t.last as String),
          type: KeyPairType.x25519,
        ),
      );
      expect(await dh.extractBytes(), decode(v['dh']));
      final keys = await deriveE2eeSasGlitch(dh, t);
      expect(keys.psk, decode(v['psk']));
      expect(keys.confirm.bytes, decode(v['confirm']));
      expect(keys.answer.bytes, decode(v['answer']));
      expect(keys.digits, v['sas']);
      await expectLater(
        deriveE2eeSasGlitch(SecretKey(List.filled(32, 0)), t),
        throwsA(isA<E2eeFailureGlitch>()),
      );
    },
  );

  late DeviceServerGlitch server;
  late E2eeDeviceGlitch a, b;
  late String seed;
  late E2eeSnapshotGlitch initial;
  setUp(() async {
    server = DeviceServerGlitch();
    a = server.device('a');
    b = server.device('b');
    seed = newE2eeCodeGlitch();
    initial = await a.commit(await a.state(), seed, {'secret': 'sentinel'});
  });
  test('v0.9.608 vault is rejected even when relabelled', () async {
    final original = <String, dynamic>{
      'generation': 1,
      'version': 1,
      'verify_key': 'jTAQM8GsMkpTlVdrqr-1mQQvITJ2w1p1C-eBvZreIE0',
      'recovery': 'voKa0Hows28gKQJkGZ84agMK2GmWAETV8gqgFKD2-UFjnUIsVnp7ZHomGN-mn6K5Z47p-RvHFMlJvYVx',
      'vault': 'nXYpWMPp0al8m4BJ8048eZOMOyAFrtP5Use46Rc8pt1c8KFSJ6FeYMAVSSotGPEdrocjPSo58_CVrKpBG5emePMv0mz-llMV2nLvy0vd4Q',
    };
    expect(
      () => E2eeSnapshotGlitch(original),
      throwsA(isA<E2eeFailureGlitch>()),
    );
    final previous = E2eeSnapshotGlitch({
      ...original,
      'domain': e2eeVaultDomainGlitch,
    });
    await expectLater(
      a.read(previous, 'AQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQE'),
      throwsA(isA<E2eeFailureGlitch>()),
    );
    expect(
      () => E2eeSnapshotGlitch({...server.state, 'domain': 'e2ee_devices_v1'}),
      throwsA(isA<E2eeFailureGlitch>()),
    );
  });

  test(
    'an active approval expires at the exact second even after digits match',
    () async {
      final invite = await b.request(initial);
      final state = await a.state();
      final pair = await a.challenge(state, seed, state.requests.single);
      await b.advance(await b.state(), invite);
      await a.advance(await a.state(), pair);
      server.now = invite.expires - 1;
      await b.advance(await b.state(), invite);
      await a.advance(await a.state(), pair);
      expect(pair.digits, isNotNull);
      expect(invite.digits, pair.digits);
      server.now = invite.expires;
      await expectLater(
        a.approve(await a.state(), seed, pair),
        throwsA(
          isA<E2eeFailureGlitch>().having((e) => e.code, 'code', 'expired'),
        ),
      );
      expect((await b.state()).approvals, isEmpty);
    },
  );

  test('approval, replay and all-device revocation', () async {
    final invite = await b.request(initial);
    final pending = await a.state();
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
    final granted = await b.state();
    expect(await b.accept(granted, invite), seed);
    await expectLater(
      b.accept(granted, invite),
      throwsA(isA<E2eeFailureGlitch>()),
    );
    for (final secret in [seed, 'sentinel']) {
      expect(server.calls.any((c) => c.contains(secret)), false);
    }
    final next = newE2eeCodeGlitch();
    final rotated = await a.commit(
      granted,
      seed,
      await a.read(granted, seed),
      newSeed: next,
    );
    await expectLater(b.read(rotated, seed), throwsA(isA<E2eeFailureGlitch>()));
    expect(base64Url.decode(rotated.recovery), hasLength(60));
    expect(rotated.recovery, isNot(granted.recovery));
    expect((await b.read(rotated, next))['secret'], 'sentinel');
  });
  test(
    'request binding, early approval, mismatch, cancellation and expiry',
    () async {
      final invite = await b.request(initial);
      final pending = await a.state(), request = pending.requests.single;
      final failure = throwsA(isA<E2eeFailureGlitch>());
      for (final field in [
        'server',
        'nonce',
        'device_id',
        'id',
        'expires',
        'generation',
      ]) {
        final old = request[field];
        request[field] = field == 'expires' ? 369 : newE2eeCodeGlitch();
        await expectLater(a.challenge(pending, seed, request), failure);
        request[field] = old;
      }
      final pair = await a.challenge(pending, seed, request);
      await expectLater(a.approve(await a.state(), seed, pair), failure);
      await b.advance(await b.state(), invite);
      await a.advance(await a.state(), pair);
      await b.advance(await b.state(), invite);
      await a.advance(await a.state(), pair);
      await a.reject(await a.state(), seed, pair);
      await expectLater(a.approve(await a.state(), seed, pair), failure);
      await expectLater(b.accept(await b.state(), invite), failure);
      final cancelled = await b.request(initial);
      await b.cancel(cancelled);
      await expectLater(b.advance(await b.state(), cancelled), failure);
      final late = await b.request(initial);
      server.now += 270;
      await expectLater(b.advance(await b.state(), late), failure);
      await expectLater(
        server.device('a', account: 'x').read(initial, seed),
        throwsA(isA<SecretBoxAuthenticationError>()),
      );
    },
  );

  for (final (step, field) in [
    ('challenge', 'signature'),
    ('challenge', 'nonce'),
    ('reveal', 'public_key'),
    ('answer', 'public_key'),
    ('answer', 'mac'),
    ('confirm', 'mac'),
  ]) {
    test('reject changed $step $field', () async {
      final invite = await b.request(initial);
      final pending = await a.state();
      final p = await a.challenge(pending, seed, pending.requests.single);
      final r = (server.state['requests'] as List).single;
      final failure = throwsA(isA<E2eeFailureGlitch>());
      if (field != 'signature') await b.advance(await b.state(), invite);
      if (step != 'challenge') await a.advance(await a.state(), p);
      if (step == 'confirm') await b.advance(await b.state(), invite);
      r[step][field] = newE2eeCodeGlitch();
      final old = step == 'confirm' || step == 'reveal';
      await expectLater(
        old
            ? a.advance(await a.state(), p)
            : b.advance(await b.state(), invite),
        failure,
      );
      expect(p.digits, isNull);
      expect((await b.state()).approvals, isEmpty);
    });
  }
  test(
    'tampered approval, vault substitution and stale commits fail closed',
    () async {
      final invite = await b.request(initial);
      final pending = await a.state();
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
      final approved = await b.state();
      approved.approvals.single['device_id'] = 'other';
      await expectLater(
        b.accept(approved, invite),
        throwsA(isA<E2eeFailureGlitch>()),
      );
      final updated = await a.commit(initial, seed, {'secret': 'second'});
      await expectLater(b.commit(initial, seed, {}), throwsStateError);
      updated.data['vault'] = initial.vault;
      await expectLater(
        a.read(updated, seed),
        throwsA(isA<SecretBoxAuthenticationError>()),
      );
      expect((await a.read(await a.state(), seed))['secret'], 'second');
    },
  );
  test('concurrent bootstrap accepts one registration', () async {
    final empty = DeviceServerGlitch();
    final one = empty.device('one'), two = empty.device('two');
    final snapshot = await one.state();
    final results = await Future.wait([
      for (final d in [one, two])
        d.commit(snapshot, seed, {}).then((_) => true, onError: (_) => false),
    ]);
    expect(results.where((r) => r), hasLength(1));
  });
}
