import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:cryptography/cryptography.dart' hide Hmac;

Future<List<int>> hpkePskGlitch({
  required SimpleKeyPair local,
  required List<int> remote,
  required List<int> psk,
  required List<int> id,
  required List<int> info,
  required List<int> aad,
  required List<int> input,
  required bool seal,
}) async {
  if (remote.length != 32 || psk.length != 32 || id.isEmpty) {
    throw const FormatException();
  }
  final own = (await local.extractPublicKey()).bytes;
  final dh = await (await X25519().sharedSecretKey(
    keyPair: local,
    remotePublicKey: SimplePublicKey(remote, type: KeyPairType.x25519),
  )).extractBytes();
  if (dh.every((b) => b == 0)) throw const FormatException();
  final kem = [...ascii.encode('HPKE-v1KEM'), 0, 32];
  final suite = [...ascii.encode('HPKE-v1HPKE'), 0, 32, 0, 1, 0, 1];
  List<int> extract(
    List<int> prefix,
    String label,
    List<int> ikm, [
    List<int> salt = const [],
  ]) => Hmac(
    sha256,
    salt,
  ).convert([...prefix, ...ascii.encode(label), ...ikm]).bytes;
  List<int> expand(
    List<int> prefix,
    List<int> prk,
    String label,
    List<int> context,
    int length,
  ) => Hmac(sha256, prk)
      .convert([0, length, ...prefix, ...ascii.encode(label), ...context, 1])
      .bytes
      .sublist(0, length);
  final shared = expand(
    kem,
    extract(kem, 'eae_prk', dh),
    'shared_secret',
    seal ? [...own, ...remote] : [...remote, ...own],
    32,
  );
  final context = [
    1,
    ...extract(suite, 'psk_id_hash', id),
    ...extract(suite, 'info_hash', info),
  ];
  final secret = extract(suite, 'secret', psk, shared);
  final key = SecretKey(expand(suite, secret, 'key', context, 16));
  final nonce = expand(suite, secret, 'base_nonce', context, 12);
  final aes = AesGcm.with128bits();
  if (seal) {
    final box = await aes.encrypt(
      input,
      secretKey: key,
      nonce: nonce,
      aad: aad,
    );
    return [...box.cipherText, ...box.mac.bytes];
  }
  return aes.decrypt(
    SecretBox.fromConcatenation(
      [...nonce, ...input],
      nonceLength: 12,
      macLength: 16,
    ),
    secretKey: key,
    aad: aad,
  );
}
