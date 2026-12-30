import 'package:mangayomi/glitch/services/http/sni_fragment_glitch.dart';
import 'package:mangayomi/glitch/services/wireguard/exit_route_glitch.dart';
import 'package:media_kit/media_kit.dart';
import 'package:mangayomi/services/http/hls_proxy.dart';

final playerProtocolsGlitch = [
  ...const PlayerConfiguration().protocolWhitelist,
  'httpproxy',
];

String mpvExitProxyGlitch(int? port) =>
    port == null ? '' : 'http://127.0.0.1:$port';

Future<Map<String, String>?> applyPlayerExitGlitch(
  Player player,
  Map<String, String>? headers, {
  required String url,
  bool mihon = false,
}) async {
  final exit = ExitRouteGlitch.of(headers);
  final port = exit != null
      ? await ExitRouteGlitch.port(exit)
      : mihon && !ExitRouteGlitch.loopback(Uri.tryParse(url)?.host ?? '')
      ? GlitchSniProxy.managedPort
      : null;
  final native = player.platform;
  if (native is NativePlayer) {
    await native.setProperty('network-timeout', '35');
    await native.setProperty('http-proxy', mpvExitProxyGlitch(port));
  } else if (exit != null) {
    throw ExitUnavailableGlitch(exit, 'this player cannot use an exit');
  }
  if (HlsProxyService.instance.ownsPlaylistGlitch(url)) return null;
  return ExitRouteGlitch.strip(headers);
}
