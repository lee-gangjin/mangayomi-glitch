import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/services/upscale/remote_upscale_glitch.dart';

import '../upscale/fake_assistant_token_glitch.dart';

import 'package:mangayomi/services/wireguard/exit_assistant_glitch.dart';
import 'package:mangayomi/services/wireguard/exit_route_glitch.dart';
import 'package:mangayomi/services/wireguard/exit_store_glitch.dart';

void main() {
  HttpOverrides.global = null;

  late HttpServer assistant;
  late Directory directory;
  late Map<String, String> secrets;
  late List<Map<String, dynamic>> peers;
  late List<String?> tokens;
  late (int, String)? failure;
  late bool wireguard;

  Future<void> configure(String url, [String token = 'secret']) async {
    RemoteUpscaleConfigStoreGlitch.reset();
    await RemoteUpscaleConfigStoreGlitch.write(
      RemoteUpscaleConfigGlitch(url: url, token: token),
    );
  }

  setUp(() async {
    secrets = {};
    peers = [];
    tokens = [];
    failure = null;
    wireguard = true;
    directory = await Directory.systemTemp.createTemp('glitch-exit-');
    RemoteUpscaleConfigStoreGlitch.fileProvider = () async =>
        File('${directory.path}/assistant.json');
    fakeAssistantTokenGlitch(secrets);
    ExitSecretsGlitch.read = (key) async => secrets[key];
    ExitSecretsGlitch.write = (key, value) async =>
        value == null ? secrets.remove(key) : secrets[key] = value;
    exitPublicKeyGlitch = (private) =>
        Uint8List.fromList(private.reversed.toList());
    exitDeviceLabelGlitch = () async => '거실 폰';
    assistant = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    assistant.listen((request) async {
      final body = await utf8.decoder.bind(request).join();
      tokens.add(request.headers.value(HttpHeaders.authorizationHeader));
      request.response.headers.contentType = ContentType.json;
      if (request.uri.path == '/v1/health') {
        request.response.write(
          jsonEncode({
            'wireguard': {'enabled': wireguard, 'port': 51820},
          }),
        );
      } else if (request.method != 'POST' ||
          request.uri.path != '/v1/wireguard/peer') {
        request.response.statusCode = 404;
        request.response.write('{}');
      } else if (failure case (final status, final code)?) {
        request.response.statusCode = status;
        request.response.write(
          jsonEncode({
            'error': {'code': code},
          }),
        );
      } else {
        peers.add(jsonDecode(body) as Map<String, dynamic>);
        request.response.write(
          jsonEncode({
            'server_public_key': 'U0VSVkVS',
            'port': 51820,
            'address': '10.66.0.7/32',
            'dns': '10.66.0.1',
            'allowed_ips': '0.0.0.0/0',
            'keepalive': 25,
          }),
        );
      }
      await request.response.close();
    });
    await configure('http://127.0.0.1:${assistant.port}');
  });

  tearDown(() async {
    await assistant.close(force: true);
    RemoteUpscaleConfigStoreGlitch.reset();
    await directory.delete(recursive: true);
  });

  test('the device registers its key and gets a wg-quick config', () async {
    final config = await enrolAssistantExitGlitch();
    final private = secrets[exitAssistantKeyGlitch]!;
    expect(base64Decode(private), hasLength(32));
    expect(peers.single, {
      'public_key': base64Encode(base64Decode(private).reversed.toList()),
      'label': '거실 폰',
    });
    expect(tokens.single, 'Bearer secret');
    expect(
      config,
      '[Interface]\n'
      'PrivateKey = $private\n'
      'Address = 10.66.0.7/32\n'
      'DNS = 10.66.0.1\n'
      '[Peer]\n'
      'PublicKey = U0VSVkVS\n'
      'AllowedIPs = 0.0.0.0/0\n'
      'Endpoint = 127.0.0.1:51820\n'
      'PersistentKeepalive = 25\n',
    );
    await enrolAssistantExitGlitch();
    expect(secrets[exitAssistantKeyGlitch], private);
    expect(peers.last['public_key'], peers.first['public_key']);
  });

  test('every refusal of the Assistant is explained', () async {
    for (final (status, code, reason) in [
      (503, 'wireguard_disabled', 'WireGuard turned off'),
      (503, 'wireguard_full', 'no free WireGuard address'),
      (403, 'token_required', 'needs an access token'),
      (401, 'unauthorized', 'rejected the access token'),
      (400, 'bad_request', 'rejected the device key'),
      (500, 'internal', 'did not register this device (internal)'),
    ]) {
      failure = (status, code);
      await expectLater(
        enrolAssistantExitGlitch(),
        throwsA(
          isA<ExitUnavailableGlitch>()
              .having((e) => e.exit, 'exit', exitAssistantGlitch)
              .having((e) => e.reason, 'reason', contains(reason)),
        ),
        reason: code,
      );
    }
    expect(peers, isEmpty);
  });

  test(
    'an Assistant that is missing, unreachable or too old is reported',
    () async {
      await configure('http://127.0.0.1:${assistant.port}/missing');
      await expectLater(
        enrolAssistantExitGlitch(),
        throwsA(
          isA<ExitUnavailableGlitch>().having(
            (e) => e.reason,
            'reason',
            contains('too old'),
          ),
        ),
      );
      await configure('');
      await expectLater(
        enrolAssistantExitGlitch(),
        throwsA(
          isA<ExitUnavailableGlitch>().having(
            (e) => e.reason,
            'reason',
            contains('not set up'),
          ),
        ),
      );
      expect(await exitAssistantOfferedGlitch(), isFalse);
      final port = assistant.port;
      await assistant.close(force: true);
      await configure('http://127.0.0.1:$port');
      await expectLater(
        enrolAssistantExitGlitch(),
        throwsA(
          isA<ExitUnavailableGlitch>().having(
            (e) => e.reason,
            'reason',
            contains('cannot be reached'),
          ),
        ),
      );
    },
  );

  test('health tells whether the Assistant offers an exit', () async {
    expect(await exitAssistantOfferedGlitch(), isTrue);
    wireguard = false;
    expect(await exitAssistantOfferedGlitch(), isFalse);
  });
}
