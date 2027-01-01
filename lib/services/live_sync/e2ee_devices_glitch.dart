import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart' as crypto;
import 'package:cryptography/cryptography.dart';

import 'e2ee_hpke_glitch.dart';

const e2eeVaultDomainGlitch = 'e2ee_fresh_v1';

class E2eeResetGlitch {
  const E2eeResetGlitch({
    this.password,
    this.proof,
    required this.token,
    required this.expires,
  });
  final String? password, proof;
  final String token;
  final int expires;
}

typedef E2eeWireGlitch = Map<String, dynamic>;
typedef E2eeCallGlitch = Future<E2eeWireGlitch> Function(
  String path,
  E2eeWireGlitch body,
);

class E2eeFailureGlitch implements Exception {
  const E2eeFailureGlitch(this.code);
  final String code;
}

void _check(bool ok, [String code = 'invalid']) {
  if (!ok) throw E2eeFailureGlitch(code);
}

String _encode(List<int> bytes) => base64UrlEncode(bytes).replaceAll('=', '');
List<int> _decode(String text, int length) {
  _check(text.length <= 87382);
  final bytes = base64Url.decode(base64Url.normalize(text));
  _check(
    _encode(bytes) == text &&
        (length == 0
            ? bytes.length >= 28 && bytes.length <= 65536
            : bytes.length == length),
  );
  return bytes;
}

List<int> _bytes(Object value) => utf8.encode(jsonEncode(value));
List<int> _mac(List<int> key, List<int> input) =>
    crypto.Hmac(crypto.sha256, key).convert(input).bytes;
List<int> _derive(List<int> seed, String purpose) =>
    _mac(seed, utf8.encode('$e2eeVaultDomainGlitch/$purpose'));
String newE2eeCodeGlitch() => _randomBytes(32);
String _randomBytes(int length) {
  final random = Random.secure();
  return _encode(List.generate(length, (_) => random.nextInt(256)));
}

class E2eeSnapshotGlitch {
  E2eeSnapshotGlitch(this.data) {
    _check(data['domain'] == e2eeVaultDomainGlitch, 'unavailable');
    _check(
      generation >= 0 && version >= generation && version <= 9007199254740991,
    );
    if (generation == 0) {
      _check(version == 0 && verifyKey == '' && vault == '' && recovery == '');
    } else {
      _decode(verifyKey, 32);
      _decode(vault, 0);
      _decode(recovery, 60);
    }
  }
  final E2eeWireGlitch data;
  int get generation => data['generation'] as int;
  int get version => data['version'] as int;
  String get verifyKey => data['verify_key'] as String;
  String get vault => data['vault'] as String;
  String get recovery => data['recovery'] as String;
  String get knownHash =>
      _hash(utf8.encode('$verifyKey.$vault.${data['recovery'] ?? ''}'));
  Iterable<E2eeWireGlitch> get requests =>
      (data['requests'] as List).cast<E2eeWireGlitch>();
  Iterable<E2eeWireGlitch> get approvals =>
      (data['approvals'] as List).cast<E2eeWireGlitch>();
}

const e2eeSasGlitch = 'e2ee_sas_v1';

String _hash(List<int> input) => _encode(crypto.sha256.convert(input).bytes);

Future<({List<int> psk, Mac confirm, Mac answer, String digits})>
deriveE2eeSasGlitch(SecretKey secret, List<Object> transcript) async {
  final dh = await secret.extractBytes();
  _check(dh.length == 32 && dh.any((v) => v != 0));
  final hkdf = Hkdf(hmac: Hmac.sha256(), outputLength: 32);
  Future<List<int>> expand(String label) async => (await hkdf.deriveKey(
    secretKey: secret,
    info: _bytes([label, ...transcript]),
  )).extractBytes();
  final info = _bytes(transcript);
  final n = (await expand('sas')).take(4).fold<int>(0, (a, b) => a * 256 + b);
  return (
    psk: await expand('psk'),
    confirm: Mac(_mac(await expand('confirm'), info)),
    answer: Mac(_mac(await expand('answer'), info)),
    digits: (n % 1000000).toString().padLeft(6, '0'),
  );
}

class E2eePairGlitch {
  E2eePairGlitch._(E2eeWireGlitch request, this.joining)
    : request = Map.unmodifiable(request);
  final E2eeWireGlitch request;
  final bool joining;
  SimpleKeyPair? _key;
  late final String _local;
  String? _peer;
  E2eeWireGlitch? _challenge;
  late final List<int> _info;
  List<int>? _psk;
  late final Mac _confirm, _answer;
  late final String _digits;
  void dispose() {
    _done = true;
    _display = null;
    _key?.destroy();
    _key = null;
    _psk = null;
  }

  String? _display;
  String? get digits => _display;
  bool _done = false;
  bool get finished => _done;
  String get id => request['id'] as String;
  int get expires => request['expires'] as int;
  E2eeWireGlitch get _base => {'id': id, 'generation': request['generation']};
  Future<void> _generate() async {
    _check(!finished && _key == null);
    final key = await X25519().newKeyPair();
    if (finished || _key != null) {
      key.destroy();
      throw const E2eeFailureGlitch('cancelled');
    }
    _key = key;
    _local = _encode((await key.extractPublicKey()).bytes);
  }

  Future<void> _derive(List<Object> start, String peer) async {
    _check(_peer == null);
    _peer = peer;
    final c = _challenge!;
    final t = <Object>[
      ...start,
      id,
      c['device_id'],
      c['commitment'],
      c['nonce'],
      joining ? _local : peer,
      joining ? peer : _local,
    ];
    _info = _bytes(t);
    final secret = await X25519().sharedSecretKey(
      keyPair: _key!,
      remotePublicKey: SimplePublicKey(
        _decode(peer, 32),
        type: KeyPairType.x25519,
      ),
    );
    try {
      final keys = await deriveE2eeSasGlitch(secret, t);
      _check(!finished);
      _psk = keys.psk;
      _answer = keys.answer;
      _confirm = keys.confirm;
      _digits = keys.digits;
    } finally {
      secret.destroy();
    }
  }
}

class E2eeDeviceGlitch {
  E2eeDeviceGlitch(
    this.server,
    this.account,
    this.device,
    this.call, {
    int Function()? clock,
    this.supportsStateKnown = false,
  }) : now = clock ?? (() => DateTime.now().millisecondsSinceEpoch ~/ 1000);
  final String server, account, device;
  final E2eeCallGlitch call;
  final int Function() now;
  final bool supportsStateKnown;
  Future<E2eeSnapshotGlitch> state({E2eeSnapshotGlitch? known}) async {
    final cached = supportsStateKnown && known?.generation != 0 ? known : null;
    var data = await call('state', {
      if (cached != null)
        'known': {
          'generation': cached.generation,
          'version': cached.version,
          'hash': cached.knownHash,
        },
    });
    if (data['unchanged'] == true) {
      if (cached != null &&
          data['domain'] == e2eeVaultDomainGlitch &&
          data['generation'] == cached.generation &&
          data['version'] == cached.version &&
          data['requests'] is List &&
          data['approvals'] is List &&
          !const ['verify_key', 'vault', 'recovery'].any(data.containsKey)) {
        return E2eeSnapshotGlitch({...cached.data, ...data});
      }
      data = await call('state', {});
      _check(data['unchanged'] != true);
    }
    return E2eeSnapshotGlitch(data);
  }

  List<Object> get _context => [e2eeVaultDomainGlitch, server, account];
  Future<SimpleKeyPair> _signer(String seed) =>
      Ed25519().newKeyPairFromSeed(_derive(_decode(seed, 32), 'sign'));
  Future<String> _verifyKey(String seed) async =>
      _encode((await (await _signer(seed)).extractPublicKey()).bytes);
  Future<String> _sign(String seed, List<Object> fields) async => _encode(
    (await Ed25519().sign(
      _bytes([e2eeVaultDomainGlitch, account, device, ...fields]),
      keyPair: await _signer(seed),
    )).bytes,
  );
  Future<String> _seal(
    List<int> key,
    List<Object> context,
    List<int> plain,
  ) async {
    final box = await AesGcm.with256bits().encrypt(
      plain,
      secretKey: SecretKey(key),
      aad: _bytes([..._context, ...context]),
    );
    final bytes = box.concatenation();
    _check(bytes.length <= 65536);
    return _encode(bytes);
  }

  Future<List<int>> _open(List<int> key, List<Object> context, String box) =>
      AesGcm.with256bits().decrypt(
        SecretBox.fromConcatenation(
          _decode(box, 0),
          nonceLength: 12,
          macLength: 16,
        ),
        secretKey: SecretKey(key),
        aad: _bytes([..._context, ...context]),
      );
  Future<Map<String, String>> read(
    E2eeSnapshotGlitch state,
    String seed,
  ) async {
    _check(await _verifyKey(seed) == state.verifyKey, 'revoked');
    final plain = await _open(_derive(_decode(seed, 32), 'vault'), [
      'vault',
      state.generation,
      state.version,
      state.verifyKey,
      state.recovery,
    ], state.vault);
    return Map<String, String>.from(jsonDecode(utf8.decode(plain)) as Map);
  }

  String fingerprint(String seed, String name, String value) =>
      _encode(_mac(_derive(_decode(seed, 32), 'local'), _bytes([name, value])));

  Future<E2eeSnapshotGlitch> commit(
    E2eeSnapshotGlitch state,
    String seed,
    Map<String, String> values, {
    String? newSeed,
    E2eeResetGlitch? reset,
    Future<void> Function(E2eeSnapshotGlitch)? beforeCommit,
  }) async {
    final first = state.generation == 0;
    if (!first && reset == null) await read(state, seed);
    final proof = reset?.proof;
    if (reset != null) {
      _check(
        reset.expires > now() && reset.expires <= now() + 300,
        'reset_expired',
      );
      _check(
        !first &&
            newSeed == null &&
            (proof == null
                ? reset.password?.isNotEmpty == true
                : reset.password == null &&
                      RegExp(r'^[A-Za-z0-9_-]{43}$').hasMatch(proof)) &&
            reset.token.isNotEmpty,
      );
    }
    final rotate = newSeed != null || reset != null;
    _check(!(first && rotate));
    final path = reset == null ? 'commit' : 'reset';
    final active = newSeed ?? seed;
    final generation = state.generation + (first || rotate ? 1 : 0);
    final version = state.version + 1;
    final verifyKey = await _verifyKey(active);
    final recovery = first || rotate ? _randomBytes(60) : state.recovery;
    final vault = await _seal(_derive(_decode(active, 32), 'vault'), [
      'vault',
      generation,
      version,
      verifyKey,
      recovery,
    ], _bytes(values));
    const legacy = <List<String>>[];
    final body = <String, dynamic>{
      'generation': generation,
      'version': version,
      'verify_key': verifyKey,
      'recovery': recovery,
      'vault': vault,
      if (reset == null) 'legacy': legacy else 'expires': reset.expires,
      'signature': await _sign(seed, [
        proof == null ? path : 'reset-passkey',
        generation,
        version,
        verifyKey,
        vault,
        recovery,
        if (reset == null)
          legacy
        else ...[
          _encode(crypto.sha256.convert(utf8.encode(reset.token)).bytes),
          reset.expires,
          if (proof != null)
            _encode(crypto.sha256.convert(utf8.encode(proof)).bytes),
        ],
      ]),
    };
    final next = E2eeSnapshotGlitch({
      'domain': e2eeVaultDomainGlitch,
      ...body,
      'requests': [],
      'approvals': [],
    });
    await beforeCommit?.call(next);
    await call(path, {
      ...body,
      'password': ?reset?.password,
      'reset_proof': ?proof,
    });
    return next;
  }

  List<Object> _start(E2eeSnapshotGlitch state, E2eeWireGlitch r) => [
    e2eeVaultDomainGlitch,
    server,
    account,
    'request',
    state.generation,
    state.verifyKey,
    r['device_id'],
    r['nonce'],
    r['expires'],
  ];

  void _valid(E2eeSnapshotGlitch state, E2eeWireGlitch r) {
    final time = now(), expires = r['expires'] as int;
    _check(expires > time && expires <= time + 300, 'expired');
    _check(
      state.generation > 0 &&
          r['generation'] == state.generation &&
          r['server'] == server &&
          r['device_id'] is String &&
          r['id'] == _hash(_bytes(_start(state, r))),
    );
    _decode(r['nonce'] as String, 32);
  }

  Future<E2eePairGlitch> request(E2eeSnapshotGlitch state) async {
    final r = <String, dynamic>{
      'server': server,
      'generation': state.generation,
      'device_id': device,
      'expires': now() + 270,
      'nonce': newE2eeCodeGlitch(),
    };
    r['id'] = _hash(_bytes(_start(state, r)));
    _valid(state, r);
    await call('request', r);
    return E2eePairGlitch._(r, true);
  }

  String _commit(List<Object> start, String pub) =>
      _hash([...ascii.encode(pub), ..._bytes(start)]);

  Future<E2eePairGlitch> challenge(
    E2eeSnapshotGlitch state,
    String seed,
    E2eeWireGlitch r,
  ) async {
    await read(state, seed);
    _valid(state, r);
    _check(
      state.requests.contains(r) &&
          r['device_id'] != device &&
          r['challenge'] == null &&
          r['reveal'] == null &&
          r['answer'] == null &&
          r['confirm'] == null,
    );
    final p = E2eePairGlitch._(r, false);
    await p._generate();
    final commitment = _commit(_start(state, r), p._local),
        nonce = newE2eeCodeGlitch();
    final body = {
      ...p._base,
      'commitment': commitment,
      'nonce': nonce,
      'signature': await _sign(seed, [
        'challenge',
        state.generation,
        p.id,
        commitment,
        nonce,
      ]),
    };
    p._challenge = {...body, 'device_id': device};
    await call('challenge', body);
    return p;
  }

  Future<void> cancel(E2eePairGlitch p) async {
    _check(p.joining && p.request['device_id'] == device);
    p.dispose();
    await call('cancel', p._base);
  }

  Future<void> reject(
    E2eeSnapshotGlitch state,
    String seed,
    E2eePairGlitch p,
  ) async {
    _check(!p.joining && p._challenge!['device_id'] == device);
    p.dispose();
    await call('reject', {
      ...p._base,
      'signature': await _sign(seed, ['reject', state.generation, p.id]),
    });
  }

  Future<void> _verify(
    E2eeSnapshotGlitch state,
    List<Object> fields,
    String signature,
  ) async {
    _check(
      await Ed25519().verify(
        _bytes(fields),
        signature: Signature(
          _decode(signature, 64),
          publicKey: SimplePublicKey(
            _decode(state.verifyKey, 32),
            type: KeyPairType.ed25519,
          ),
        ),
      ),
    );
  }

  Future<void> advance(E2eeSnapshotGlitch state, E2eePairGlitch p) async {
    _check(!p.finished);
    _valid(state, p.request);
    final r = state.requests.where((r) => r['id'] == p.id).singleOrNull;
    if (r == null) throw const E2eeFailureGlitch('cancelled');
    _valid(state, r);
    final start = _start(state, r);
    E2eeWireGlitch? step(String name, String? who) {
      final v = r[name] as E2eeWireGlitch?;
      if (v != null) {
        _check(
          v['id'] == p.id &&
              v['generation'] == state.generation &&
              v['device_id'] == who,
        );
      }
      return v;
    }

    final signer = r['challenge']?['device_id'] as String?;
    final c = step('challenge', signer);
    final newDevice = r['device_id'] as String;
    final reveal = step('reveal', newDevice),
        answer = step('answer', signer),
        confirm = step('confirm', newDevice);
    _check(p.joining ? newDevice == device : signer == device);
    if (c == null) {
      _check(
        p._challenge == null &&
            reveal == null &&
            answer == null &&
            confirm == null,
      );
      return;
    }
    _check(signer != null && signer != newDevice);
    if (p._challenge == null) {
      _check(p.joining && reveal == null && answer == null && confirm == null);
      _decode(c['nonce'] as String, 32);
      _decode(c['commitment'] as String, 32);
      await _verify(state, [
        e2eeVaultDomainGlitch,
        account,
        signer!,
        'challenge',
        state.generation,
        p.id,
        c['commitment'],
        c['nonce'],
      ], c['signature'] as String);
      p._challenge = Map.unmodifiable(c);
      await p._generate();
      _check(!p.finished);
      await call('reveal', {...p._base, 'public_key': p._local});
      return;
    }
    _check(p._challenge!.entries.every((e) => c[e.key] == e.value));
    if (reveal == null) {
      _check(
        !p.joining && p._peer == null && answer == null && confirm == null,
      );
      return;
    }
    final joiningKey = reveal['public_key'] as String;
    if (!p.joining && p._peer == null) {
      _check(answer == null && confirm == null);
      await p._derive(start, joiningKey);
      _check(!p.finished);
      await call('answer', {
        ...p._base,
        'public_key': p._local,
        'mac': _encode(p._answer.bytes),
      });
      return;
    }
    _check(joiningKey == (p.joining ? p._local : p._peer));
    if (answer == null) {
      _check(p.joining && p._peer == null && confirm == null);
      return;
    }
    final oldKey = answer['public_key'] as String;
    _check(_commit(start, oldKey) == c['commitment']);
    if (p.joining && p._peer == null) {
      _check(confirm == null);
      await p._derive(start, oldKey);
      _check(
        !p.finished && Mac(_decode(answer['mac'] as String, 32)) == p._answer,
      );
      await call('confirm', {...p._base, 'mac': _encode(p._confirm.bytes)});
    } else {
      _check(
        oldKey == (p.joining ? p._peer : p._local) &&
            Mac(_decode(answer['mac'] as String, 32)) == p._answer,
      );
      if (confirm == null) {
        _check(!p.joining && p.digits == null);
        return;
      }
      _check(Mac(_decode(confirm['mac'] as String, 32)) == p._confirm);
    }
    _valid(state, p.request);
    p._display = p._digits;
  }

  Future<void> approve(
    E2eeSnapshotGlitch state,
    String seed,
    E2eePairGlitch p,
  ) async {
    _check(!p.joining && p.digits != null);
    await advance(state, p);
    _check(!p.finished);
    p._done = true;
    await read(state, seed);
    final key = await X25519().newKeyPair();
    final enc = _encode((await key.extractPublicKey()).bytes);
    final box = _encode(
      await hpkePskGlitch(
        local: key,
        remote: _decode(p._peer!, 32),
        psk: p._psk!,
        id: _decode(p.id, 32),
        info: p._info,
        aad: _bytes([p.id, enc]),
        input: _decode(seed, 32),
        seal: true,
      ),
    );
    _valid(state, p.request);
    await call('approve', {
      ...p._base,
      'public_key': enc,
      'box': box,
      'signature': await _sign(seed, [
        'approve',
        state.generation,
        p.id,
        enc,
        box,
      ]),
    });
  }

  Future<String> accept(E2eeSnapshotGlitch state, E2eePairGlitch p) async {
    _check(
      !p.finished &&
          p.joining &&
          p.digits != null &&
          p.request['device_id'] == device,
    );
    _valid(state, p.request);
    final a = state.approvals.where((a) => a['id'] == p.id).singleOrNull;
    if (a == null) throw const E2eeFailureGlitch('cancelled');
    p._done = true;
    final signer = a['device_id'] as String, enc = a['public_key'] as String;
    _check(
      signer == p._challenge!['device_id'] &&
          a['generation'] == state.generation,
    );
    await _verify(state, [
      e2eeVaultDomainGlitch,
      account,
      signer,
      'approve',
      state.generation,
      p.id,
      enc,
      a['box'],
    ], a['signature'] as String);
    final seed = _encode(
      await hpkePskGlitch(
        local: p._key!,
        remote: _decode(enc, 32),
        psk: p._psk!,
        id: _decode(p.id, 32),
        info: p._info,
        aad: _bytes([p.id, enc]),
        input: _decode(a['box'] as String, 48),
        seal: false,
      ),
    );
    await read(state, seed);
    _valid(state, p.request);
    return seed;
  }
}
