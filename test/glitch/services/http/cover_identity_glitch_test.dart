import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/glitch/utils/thumbnail_provider_glitch.dart';
import 'package:mangayomi/services/http/custom_extended_image_provider.dart';
import 'package:mangayomi/utils/cached_network.dart';

void main() {
  test('one cover is one image for a tile, a browse tile and a header', () {
    const url = 'https://example.test/cover.jpg';
    final tile = coverProvider(url);
    final browse = coverProvider(url, cacheMaxAge: const Duration(days: 7));
    final header = thumbnailProviderGlitch(
      CustomExtendedNetworkImageProvider(url),
    );
    expect(browse, tile);
    expect(header, tile);
    expect(header.hashCode, tile.hashCode);
    expect(coverProvider('https://example.test/other.jpg'), isNot(tile));
  });
}
