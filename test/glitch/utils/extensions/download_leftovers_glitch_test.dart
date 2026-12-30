import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/glitch/utils/extensions/download_leftovers_glitch.dart';

void main() {
  test('the receipt, partial file, resume meta and subtitles of an episode '
      'are deleted with it', () async {
    final series = await Directory.systemTemp.createTemp('leftovers-glitch-');
    addTearDown(() => series.delete(recursive: true));
    const name = 'Episode 1';
    for (final tail in [
      '.mkv',
      '.mp4.complete-glitch',
      '.mp4.complete-glitch.part',
      '.mp4.part',
      '.mp4.part.meta-glitch',
    ]) {
      File('${series.path}/$name$tail').writeAsStringSync('x');
    }
    Directory('${series.path}/${name}_subtitles').createSync();
    File('${series.path}/${name}_subtitles/English.srt').writeAsStringSync('1');
    File('${series.path}/Episode 2.mp4.complete-glitch').writeAsStringSync('x');
    for (final entity in downloadLeftoversGlitch(series, name)) {
      if (entity.existsSync()) entity.deleteSync(recursive: true);
    }
    expect(series.listSync().map((e) => e.uri.pathSegments.last).toList(), [
      'Episode 2.mp4.complete-glitch',
    ]);
  });
}
