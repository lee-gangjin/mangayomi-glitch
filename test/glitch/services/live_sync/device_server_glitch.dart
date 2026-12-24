import 'dart:convert';

import 'package:cryptography/cryptography.dart';

import 'package:mangayomi/glitch/services/live_sync/e2ee_devices_glitch.dart';

class DeviceServerGlitch {
  int now = 100;
  bool loseCommit = false;
  final calls = <String>[];
  final used = <String>{};
  E2eeWireGlitch state = {
    'domain': e2eeVaultDomainGlitch,
    'generation': 0,
    'version': 0,
    'verify_key': '',
    'vault': '',
    'recovery': '',
    'requests': [],
    'approvals': [],
  };

  E2eeDeviceGlitch device(
    String id, {
    String account = 'account-a',
    String server = 'https://sync.example',
  }) => E2eeDeviceGlitch(server, account, id, (path, body) async {
    final proof = body['reset_proof'] as String?;
    calls.add(
      jsonEncode(
        {...body}
          ..remove('password')
          ..remove('reset_proof'),
      ),
    );
    final requests = state['requests'] as List;
    final approvals = state['approvals'] as List;
    final generation = body['generation'];
    Future<void> signed(List<dynamic> fields) async {
      final key = state['version'] == 0 || path == 'reset'
          ? body['verify_key']
          : state['verify_key'];
      if (!await Ed25519().verify(
        utf8.encode(
          jsonEncode([
            e2eeVaultDomainGlitch,
            account,
            id,
            proof == null ? path : 'reset-passkey',
            ...fields,
          ]),
        ),
        signature: Signature(
          base64Url.decode(base64Url.normalize(body['signature'] as String)),
          publicKey: SimplePublicKey(
            base64Url.decode(base64Url.normalize(key as String)),
            type: KeyPairType.ed25519,
          ),
        ),
      )) {
        throw StateError('signature');
      }
    }

    switch (path) {
      case 'state':
        return jsonDecode(jsonEncode(state)) as E2eeWireGlitch;
      case 'reset':
      case 'commit':
        if (path == 'reset' &&
            ((proof == null
                    ? body['password'] != 'test-password'
                    : proof != 'P' * 43 || body.containsKey('password')) ||
                generation != state['generation'] + 1 ||
                body.containsKey('legacy'))) {
          throw StateError('reset');
        }
        await signed([
          generation,
          body['version'],
          body['verify_key'],
          body['vault'],
          body['recovery'],
          if (path == 'reset') ...[
            base64Url
                .encode((await Sha256().hash(utf8.encode('test-token'))).bytes)
                .replaceAll('=', ''),
            body['expires'],
            if (proof != null)
              base64Url
                  .encode((await Sha256().hash(utf8.encode(proof))).bytes)
                  .replaceAll('=', ''),
          ] else
            body['legacy'],
        ]);
        if (body['version'] != state['version'] + 1) {
          throw StateError('conflict');
        }
        if (generation != state['generation']) {
          requests.clear();
          approvals.clear();
        }
        for (final field in [
          'generation',
          'version',
          'verify_key',
          'vault',
          'recovery',
        ]) {
          state[field] = body[field];
        }
        if (loseCommit) throw StateError('lost');
      case 'request':
        if (!used.add(body['id'] as String)) throw StateError('replay');
        requests.add({...body});
      case 'challenge':
      case 'reveal':
      case 'answer':
      case 'confirm':
        if (path == 'challenge') {
          await signed([
            generation,
            body['id'],
            body['commitment'],
            body['nonce'],
          ]);
        }
        final pair = requests.singleWhere((r) => r['id'] == body['id']);
        if (pair[path] != null) throw StateError('replay');
        pair[path] = {...body, 'device_id': id};
      case 'approve':
      case 'reject':
      case 'cancel':
        if (path != 'cancel') {
          await signed([
            generation,
            body['id'],
            if (path == 'approve') ...[body['public_key'], body['box']],
          ]);
        }
        final r = requests.singleWhere((r) => r['id'] == body['id']);
        if (r['expires'] <= now ||
            r['generation'] != generation ||
            path == 'cancel' && id != r['device_id']) {
          throw StateError('expired');
        }
        requests.remove(r);
        if (path == 'approve') approvals.add({...body, 'device_id': id});
      default:
        throw StateError('path');
    }
    return {};
  }, clock: () => now);
}
