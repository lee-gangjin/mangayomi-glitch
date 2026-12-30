import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/glitch/modules/anime/utils/playback_network_glitch.dart';
import 'package:mangayomi/services/crash_report.dart';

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

  test(
    'a stream that does not open is kept and printed without its address',
    () {
      final printed = <String?>[];
      final previous = debugPrint;
      debugPrint = (message, {wrapWidth}) => printed.add(message);
      addTearDown(() => debugPrint = previous);
      for (final address in [
        'https://cdn.example.org/title/a?access=hidden.',
        'https://cdn.example.org?access=hidden',
        'https://user:hidden@cdn.example.org/a b/hidden',
      ]) {
        CrashReports.clear();
        printed.clear();
        recordPlaybackErrorGlitch('Failed to open $address');
        final report = CrashReports.reports.single;
        expect(report.source, 'anime playback');
        expect(isReportableFailure(report), isFalse);
        for (final text in [report.error, printed.single!]) {
          expect(text, contains('https://cdn.example.org'));
          expect(text, isNot(anyOf(contains('hidden'), contains('title'))));
        }
      }
      recordPlaybackErrorGlitch('Could not open codec');
      expect(printed, hasLength(1));
    },
  );
}
