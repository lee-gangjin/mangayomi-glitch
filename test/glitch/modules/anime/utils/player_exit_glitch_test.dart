import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/glitch/modules/anime/utils/player_exit_glitch.dart';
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
}
