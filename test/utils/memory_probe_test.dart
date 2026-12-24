import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/utils/memory_probe.dart';

MemorySample sample({
  int rss = 0,
  int cacheBytes = 0,
  int cacheMax = 64 << 20,
  int count = 0,
  int maxCount = 1000,
  int live = 0,
}) => MemorySample(
  rssBytes: rss,
  imageCacheBytes: cacheBytes,
  imageCacheMaxBytes: cacheMax,
  imageCacheCount: count,
  imageCacheMaxCount: maxCount,
  liveImages: live,
);

/// The point of this is to answer two questions on a television that cannot be
/// answered from a desktop: what the image cache budget should be, and whether
/// decoding pages smaller would help. Both need numbers from the device.
void main() {
  // MemorySample.take reads PaintingBinding.instance.
  TestWidgetsFlutterBinding.ensureInitialized();

  group('reading one sample', () {
    test('a zero budget does not divide by it', () {
      expect(sample(cacheBytes: 10, cacheMax: 0).cacheFullness, 0);
      expect(sample(cacheBytes: 10, cacheMax: 0).atCeiling, false);
    });
  });

  group('what the samples add up to', () {
    test('peaks survive a later dip, which is the point of tracking them', () {
      // A device dies from the spike, not from the average.
      var stats = const MemoryStats()
          .add(sample(rss: 300 << 20, cacheBytes: 60 << 20, count: 90))
          .add(sample(rss: 120 << 20, cacheBytes: 10 << 20, count: 12));

      expect(stats.peakRssBytes, 300 << 20);
      expect(stats.peakCacheBytes, 60 << 20);
      expect(stats.peakCacheCount, 90);
      expect(stats.latest!.rssBytes, 120 << 20, reason: 'latest is still now');
    });

    test('no samples is not a division by zero', () {
      expect(const MemoryStats().ceilingShare, 0);
      expect(const MemoryStats().latest, isNull);
    });
  });

  group('the probe', () {
    test('starting twice does not sample twice as fast', () {
      final probe = MemoryProbe();
      addTearDown(probe.dispose);

      probe.start();
      final after = probe.stats.samples;
      probe.start();

      expect(probe.isRunning, true);
      expect(probe.stats.samples, after, reason: 'the second start is a no-op');
    });
  });
}
