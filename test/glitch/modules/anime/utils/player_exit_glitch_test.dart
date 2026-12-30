import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/glitch/modules/anime/utils/player_exit_glitch.dart';
import 'package:mangayomi/glitch/services/http/sni_fragment_glitch.dart';
import 'package:media_kit/media_kit.dart';

void main() {
  test('a stream fetched through the local proxy may open its segments', () {
    expect(mpvExitProxyGlitch(48799), 'http://127.0.0.1:48799');
    expect(playerProtocolsGlitch, contains('httpproxy'));
    expect(
      playerProtocolsGlitch,
      containsAll(const PlayerConfiguration().protocolWhitelist),
    );
  });

  test('only a remote stream goes through the local proxy', () async {
    await GlitchSniProxy.start(const SniFragmentConfig(), const SniProxyDns());
    addTearDown(GlitchSniProxy.stop);
    final port = GlitchSniProxy.managedPort;
    expect(port, isNotNull);
    final player = _Player();
    for (final (url, proxy) in [
      ('https://media.example.org/a.m3u8', 'http://127.0.0.1:$port'),
      ('http://127.0.0.1:50000/proxy?url=a', ''),
    ]) {
      await applyPlayerExitGlitch(player, null, url: url, mihon: true);
      expect(player.mpv.set['http-proxy'], proxy);
      expect(player.mpv.set['network-timeout'], '35');
    }
  });
}

class _Player extends Fake implements Player {
  final mpv = _Mpv();
  @override
  PlatformPlayer get platform => mpv;
}

class _Mpv extends Fake implements NativePlayer {
  final set = <String, String>{};
  @override
  Future<void> setProperty(
    String property,
    String value, {
    bool waitForInitialization = true,
  }) async {
    set[property] = value;
  }
}
