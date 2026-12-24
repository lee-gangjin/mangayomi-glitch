import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:mangayomi/glitch/utils/custom_cover_glitch.dart';

void main() {
  List<int> page(int width, int height) {
    final image = img.Image(width: width, height: height);
    for (final pixel in image) {
      pixel.setRgb((pixel.x * 7 + pixel.y * 3) & 255, pixel.y & 255, 90);
    }
    return img.encodePng(image);
  }

  test('a large cover shrinks to a small JPEG and a small one stays as is', () {
    final large = page(1200, 1800);
    final shrunk = liveSyncCoverShrinkGlitch(large)!;
    expect(shrunk.length, lessThanOrEqualTo(liveSyncCoverBytesGlitch));
    final decoded = img.decodeImage(shrunk)!;
    expect(decoded.height, lessThanOrEqualTo(liveSyncCoverEdgeGlitch));
    expect(decoded.height, greaterThan(liveSyncCoverEdgeGlitch ~/ 2));
    expect(liveSyncCoverShrinkGlitch(shrunk), shrunk);
    expect(liveSyncCoverShrinkGlitch(large), shrunk);
    expect(liveSyncCoverHashGlitch(null), '');
    expect(liveSyncCoverEncodeGlitch(large), base64Encode(shrunk));
  });

  test('a cover hashes by what it holds, each time it is asked', () {
    final cover = [1, 2, 3];
    final first = liveSyncCoverHashGlitch(cover);
    expect(first, sha1.convert(cover).toString());
    expect(liveSyncCoverHashGlitch(cover), first);
    expect(liveSyncCoverHashGlitch([1, 2, 3]), first);
    expect(liveSyncCoverHashGlitch([1, 2, 4]), isNot(first));
  });

  test('apply keeps the original when the remote copy is its own shrink', () {
    final large = page(1200, 1800);
    final remote = liveSyncCoverEncodeGlitch(large);
    expect(liveSyncCoverApplyGlitch(large, remote), same(large));
    final shrunk = base64Decode(remote);
    expect(liveSyncCoverApplyGlitch(shrunk, remote), same(shrunk));
    expect(liveSyncCoverApplyGlitch(null, remote), shrunk);
    final other = page(300, 400);
    expect(liveSyncCoverApplyGlitch(other, remote), shrunk);
    expect(liveSyncCoverApplyGlitch(large, ''), isNull);
    expect(liveSyncCoverApplyGlitch(large, null), same(large));
    expect(liveSyncCoverApplyGlitch(large, '!!'), same(large));
  });
}
