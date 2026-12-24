import 'dart:ffi';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/glitch/services/isar_size_glitch.dart';

void main() {
  final wide = sizeOf<IntPtr>() == 8;

  test('64-bit raises the Isar size limit, 32-bit keeps the default', () {
    expect(
      isarMaxSizeMiBGlitch('/none', ios: false),
      wide ? 8192 : Isar.defaultMaxSizeMiB,
    );
  });

  test('iOS reserves 2 GiB, or the existing file plus headroom', () async {
    final dir = await Directory.systemTemp.createTemp('isar_size');
    addTearDown(() => dir.delete(recursive: true));
    expect(
      isarMaxSizeMiBGlitch(dir.path, name: 'db', ios: true),
      wide ? isarIosMaxSizeMiBGlitch : Isar.defaultMaxSizeMiB,
    );
    final file = File('${dir.path}/db.isar');
    file.openSync(mode: FileMode.write)
      ..truncateSync(3000 << 20)
      ..closeSync();
    expect(
      isarMaxSizeMiBGlitch(dir.path, name: 'db', ios: true),
      wide ? 3000 + isarIosHeadroomMiBGlitch : Isar.defaultMaxSizeMiB,
    );
  }, skip: !wide);
}
