import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/glitch/modules/anime/utils/playback_network_glitch.dart';

void main() {
  test('only remote Mihon playback uses the bundled trust roots', () {
    expect(mihonPlaybackRootsGlitch(1, isLocal: true), isNull);
    expect(mihonPlaybackRootsGlitch(null, isLocal: false), isNull);
    expect(playbackNetworkOptionsGlitch(null), isNot(contains('tls-ca-file')));
    final roots = File('roots.pem');
    final options = playbackNetworkOptionsGlitch(roots);
    expect(options['tls-verify'], 'yes');
    expect(options['tls-ca-file'], roots.path);
  });

  test('Mihon streams stay on the verifying player', () async {
    for (final url in [
      'https://media.example.org/show.m3u8',
      'https://media.example.org/show.mp4',
      'http://media.example.org/show.m3u8',
      'http://93.184.216.34:8080/show.mp4',
    ]) {
      expect(
        await playbackUrlGlitch(url, null, isLocal: false, mihon: true),
        url,
      );
    }
    for (final url in [
      'file:///a',
      'ftp://example.org/a',
      'http:///a',
      'https://u@example.org/a',
      'http://u:p@example.org/a',
    ]) {
      await expectLater(
        playbackUrlGlitch(url, null, isLocal: false, mihon: true),
        throwsFormatException,
      );
    }
  });
}
