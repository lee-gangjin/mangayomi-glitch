import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:mangayomi/services/translate/assistant_client_glitch.dart';
import 'package:mangayomi/services/upscale/remote_upscale_glitch.dart';
import 'package:mangayomi/services/wireguard/exit_route_glitch.dart';
import 'package:mangayomi/services/wireguard/exit_store_glitch.dart';
import 'package:mangayomi/services/wireguard/wireguard_tunnel_glitch.dart';
import 'package:mangayomi/services/live_sync/device_name_glitch.dart';

const exitAssistantKeyGlitch = 'glitch_exit_assistant_key';

Uint8List Function(Uint8List private) exitPublicKeyGlitch = (private) =>
    WireguardNativeGlitch.instance.publicKey(private);

Future<String> Function() exitDeviceLabelGlitch = () async {
  try {
    final name = await readDeviceNameGlitch(await deviceNameFileGlitch());
    if (name != null) return name;
  } catch (_) {}
  return Platform.localHostname;
};

String exitAssistantReasonGlitch(String code) => switch (code) {
  'wireguard_disabled' => 'Glitch Assistant has WireGuard turned off',
  'wireguard_full' => 'Glitch Assistant has no free WireGuard address',
  'token_required' => 'Glitch Assistant needs an access token for WireGuard',
  'unauthorized' => 'Glitch Assistant rejected the access token',
  'bad_request' => 'Glitch Assistant rejected the device key',
  'assistant_update_required' =>
    'Glitch Assistant is too old to offer WireGuard',
  _ => 'Glitch Assistant did not register this device ($code)',
};

Future<String> exitAssistantPrivateKeyGlitch() async {
  final stored = await ExitSecretsGlitch.read(exitAssistantKeyGlitch);
  if (stored != null && stored.isNotEmpty) return stored;
  final random = Random.secure();
  final key = base64Encode([for (var i = 0; i < 32; i++) random.nextInt(256)]);
  await ExitSecretsGlitch.write(exitAssistantKeyGlitch, key);
  return key;
}

Future<bool> exitAssistantOfferedGlitch() async {
  final settings = await RemoteUpscaleConfigStoreGlitch.read();
  if (settings.url.trim().isEmpty) return false;
  try {
    final health = await assistantHealthGlitch(settings.url, settings.token);
    return health['wireguard'] is Map && health['wireguard']['enabled'] == true;
  } catch (_) {
    return false;
  }
}

Future<String> enrolAssistantExitGlitch() async {
  ExitUnavailableGlitch failed(String reason) =>
      ExitUnavailableGlitch(exitAssistantGlitch, reason);
  final settings = await RemoteUpscaleConfigStoreGlitch.read();
  final host = Uri.tryParse(settings.url.trim())?.host ?? '';
  if (host.isEmpty) throw failed('Glitch Assistant is not set up');
  final private = await exitAssistantPrivateKeyGlitch();
  final dynamic peer;
  try {
    peer = await assistantPostGlitch(
      settings.url,
      settings.token,
      'v1/wireguard/peer',
      {
        'public_key': base64Encode(exitPublicKeyGlitch(base64Decode(private))),
        'label': await exitDeviceLabelGlitch(),
      },
      timeout: const Duration(seconds: 20),
    );
  } on HttpException catch (error) {
    throw failed(exitAssistantReasonGlitch(error.message));
  } on IOException catch (error) {
    throw failed('Glitch Assistant cannot be reached ($error)');
  } on FormatException {
    throw failed('Glitch Assistant sent an unreadable answer');
  }
  if (peer is! Map ||
      peer['server_public_key'] is! String ||
      peer['port'] is! int ||
      peer['address'] is! String) {
    throw failed('Glitch Assistant sent an unreadable answer');
  }
  return [
    '[Interface]',
    'PrivateKey = $private',
    'Address = ${peer['address']}',
    if (peer['dns'] is String) 'DNS = ${peer['dns']}',
    '[Peer]',
    'PublicKey = ${peer['server_public_key']}',
    'AllowedIPs = ${peer['allowed_ips'] ?? '0.0.0.0/0'}',
    'Endpoint = ${host.contains(':') ? '[$host]' : host}:${peer['port']}',
    if (peer['keepalive'] is int) 'PersistentKeepalive = ${peer['keepalive']}',
    '',
  ].join('\n');
}
