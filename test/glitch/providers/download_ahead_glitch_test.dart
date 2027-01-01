import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/modules/more/data_and_storage/providers/glitch_settings_backup_glitch.dart';
import 'package:mangayomi/providers/download_ahead_glitch.dart';

void main() {
  late Directory directory;
  final stores = {
    'glitch_download_ahead_novel': DownloadAheadGlitch.novel,
    'glitch_download_ahead_anime': DownloadAheadGlitch.anime,
  };
  final originals = [for (final store in stores.values) store.file];

  setUp(() {
    directory = Directory.systemTemp.createTempSync('download-ahead');
    for (final entry in stores.entries) {
      entry.value
        ..file = (() async => File('${directory.path}/${entry.key}'))
        ..current = 0;
    }
  });
  tearDown(() {
    var index = 0;
    for (final store in stores.values) {
      store
        ..file = originals[index++]
        ..current = 0;
    }
    directory.deleteSync(recursive: true);
  });

  test('stored counts are clamped and bad input falls back to off', () async {
    expect(DownloadAheadGlitch.decode('7'), 7);
    expect(DownloadAheadGlitch.decode(' 12\n'), 12);
    expect(DownloadAheadGlitch.decode('-3'), 0);
    expect(DownloadAheadGlitch.decode('900'), DownloadAheadGlitch.max);
    expect(() => DownloadAheadGlitch.decode('x'), throwsFormatException);
    final file = await DownloadAheadGlitch.novel.file();
    await file.writeAsString('many');
    expect(await DownloadAheadGlitch.novel.read(), 0);
    await file.writeAsString('1.5');
    expect(await DownloadAheadGlitch.novel.read(), 0);
    await file.writeAsString('99');
    expect(await DownloadAheadGlitch.novel.read(), DownloadAheadGlitch.max);
  });

  test('novel and anime counts round trip separately and reject '
      'values outside the range', () async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    expect(await container.read(novelDownloadAheadProviderGlitch.future), 0);
    expect(await container.read(animeDownloadAheadProviderGlitch.future), 0);
    await container.read(novelDownloadAheadProviderGlitch.notifier).set(3);
    await container.read(animeDownloadAheadProviderGlitch.notifier).set(50);
    expect(container.read(novelDownloadAheadProviderGlitch).value, 3);
    expect(DownloadAheadGlitch.novel.current, 3);
    expect(DownloadAheadGlitch.anime.current, 50);
    expect(await DownloadAheadGlitch.novel.read(), 3);
    expect(await DownloadAheadGlitch.anime.read(), 50);
    for (final value in [-1, 51]) {
      expect(
        () => container
            .read(animeDownloadAheadProviderGlitch.notifier)
            .set(value),
        throwsRangeError,
      );
    }
    expect(await DownloadAheadGlitch.anime.read(), 50);
    await container.read(novelDownloadAheadProviderGlitch.notifier).set(0);
    expect(await DownloadAheadGlitch.novel.read(), 0);
  });

  test('both files are part of the settings backup', () {
    expect(glitchBackupFilesGlitch, containsAll(stores.keys));
  });
}
