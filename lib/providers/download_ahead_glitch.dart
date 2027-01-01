import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/services/file_setting_glitch.dart';

class DownloadAheadGlitch {
  DownloadAheadGlitch._();

  static const max = 50;

  static int decode(String text) => int.parse(text.trim()).clamp(0, max);

  static final novel = FileSettingGlitch<int>(
    'glitch_download_ahead_novel',
    0,
    decode,
  );
  static final anime = FileSettingGlitch<int>(
    'glitch_download_ahead_anime',
    0,
    decode,
  );
}

final novelDownloadAheadProviderGlitch =
    AsyncNotifierProvider<DownloadAheadNotifierGlitch, int>(
      () => DownloadAheadNotifierGlitch(DownloadAheadGlitch.novel),
    );

final animeDownloadAheadProviderGlitch =
    AsyncNotifierProvider<DownloadAheadNotifierGlitch, int>(
      () => DownloadAheadNotifierGlitch(DownloadAheadGlitch.anime),
    );

class DownloadAheadNotifierGlitch extends AsyncNotifier<int>
    with SerialWritesGlitch<int> {
  DownloadAheadNotifierGlitch(this.store);
  final FileSettingGlitch<int> store;

  @override
  Future<int> build() async {
    await store.load();
    return store.current;
  }

  Future<void> set(int value) {
    RangeError.checkValueInInterval(value, 0, DownloadAheadGlitch.max, 'value');
    return writeGlitch(() => store.save(value));
  }
}
