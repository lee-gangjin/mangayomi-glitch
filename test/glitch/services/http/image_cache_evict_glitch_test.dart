import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/services/http/custom_extended_image_provider.dart';

void main() {
  test('the oldest files go until the folder fits', () {
    final directory = Directory.systemTemp.createTempSync('image_cache_evict');
    addTearDown(() => directory.deleteSync(recursive: true));
    final day = DateTime(2026, 1, 1);
    for (final (index, name) in ['c', 'a', 'sub/b', 'd'].indexed) {
      File('${directory.path}/$name')
        ..createSync(recursive: true)
        ..writeAsBytesSync(List.filled(100, 0))
        ..setLastAccessedSync(day.add(Duration(days: index)))
        ..setLastModifiedSync(day.add(Duration(days: index)));
    }
    List<String> left() => [
      for (final file in directory.listSync(recursive: true).whereType<File>())
        file.path.substring(directory.path.length + 1),
    ]..sort();

    evictOldestFiles(directory.path, 400);
    expect(left(), ['a', 'c', 'd', 'sub/b']);
    evictOldestFiles(directory.path, 250);
    expect(left(), ['d', 'sub/b']);
  });
}
