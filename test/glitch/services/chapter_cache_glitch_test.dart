import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/services/chapter_cache.dart';

void main() {
  test('a trim within a minute of the last one is skipped', () {
    final dir = Directory('cache-a');
    final t0 = DateTime(2026, 11, 22, 12);
    expect(chapterCacheTrimThrottledGlitch(dir, now: t0), isFalse);
    expect(
      chapterCacheTrimThrottledGlitch(
        dir,
        now: t0.add(const Duration(seconds: 30)),
      ),
      isTrue,
    );
    expect(
      chapterCacheTrimThrottledGlitch(Directory('cache-b'), now: t0),
      isFalse,
    );
    expect(
      chapterCacheTrimThrottledGlitch(
        dir,
        now: t0.add(const Duration(minutes: 2)),
      ),
      isFalse,
    );
  });
}
