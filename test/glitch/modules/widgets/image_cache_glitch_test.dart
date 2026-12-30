import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/services/reader/decoded_image_budget.dart';

void main() {
  test('raises the upstream mobile cap and never lowers a larger one', () {
    final cache = ImageCache()
      ..maximumSize = 100
      ..maximumSizeBytes = 64 << 20;
    configureImageCacheGlitch(cache, true);
    expect(cache.maximumSize, 100);
    expect(cache.maximumSizeBytes, imageCacheMobileMaxBytesGlitch);

    cache.maximumSizeBytes = 512 << 20;
    configureImageCacheGlitch(cache, true);
    expect(cache.maximumSizeBytes, 512 << 20);

    final desktop = ImageCache()
      ..maximumSize = 1000
      ..maximumSizeBytes = 256 << 20;
    configureImageCacheGlitch(desktop, false);
    expect(desktop.maximumSize, 1000);
    expect(desktop.maximumSizeBytes, 256 << 20);
  });
}
